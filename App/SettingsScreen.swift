import AccountKit
import BillingKit
import DataKit
import DesignKit
import NotifyKit
import SwiftUI
import TelemetryKit
import UIKit
import UXKit

/// The screen most apps grow by month two: account, reminders, privacy, support.
/// It is also the demo for UXKit, NotifyKit and the analytics consent gate.
struct SettingsScreen: View {
    let account: AccountService
    let billing: BillingService
    let store: LocalStore
    let sync: SyncEngine?
    let appStoreURL: URL?
    let openPaywall: () -> Void
    let openDeveloper: () -> Void

    @Environment(\.theme) private var theme
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    @AppStorage("analyticsConsent") private var analyticsConsent = false
    @AppStorage("requireBiometricUnlock") private var biometricUnlock = false
    @State private var permission: NotifyPermission = .notDetermined
    @State private var cameraStatus: PermissionAuthorization = .notDetermined
    @State private var photosStatus: PermissionAuthorization = .notDetermined
    @State private var biometry: BiometryKind = .none
    @State private var sheet: ActiveSheet?
    @State private var email = ""
    @State private var password = ""
    @State private var newPassword = ""
    @State private var message: String?

    /// One sheet slot: two `.sheet` modifiers on the same view can drop one another.
    private enum ActiveSheet: String, Identifiable {
        case primer, feedback, cameraPrimer, photosPrimer
        var id: String { rawValue }
    }

    var body: some View {
        Form {
            premiumSection
            accountSection
            remindersSection
            permissionsSection
            securitySection
            privacySection
            aboutSection
        }
        .scrollContentBackground(.hidden)
        .background(theme.background)
        .task { await refreshPermissions() }
        .onChange(of: scenePhase) { _, phase in
            // The user may have changed permission in iOS Settings while away.
            guard phase == .active else { return }
            Task { await refreshPermissions() }
        }
        .sheet(item: $sheet) { which in
            switch which {
            case .primer:
                NotificationPrimer(title: "One nudge a week", message: "A quiet reminder at a time you choose.") { result in
                    sheet = nil
                    permission = result ?? .notDetermined
                    if result == .authorized || result == .provisional {
                        Task { _ = await PushRegistrar.shared.register() }
                        scheduleWeekly()
                    }
                }
                .background(theme.background)
            case .cameraPrimer:
                PermissionPrimer(kind: .camera) { result in
                    sheet = nil
                    cameraStatus = result ?? .notDetermined
                }
                .background(theme.background)
            case .photosPrimer:
                PermissionPrimer(kind: .photos) { result in
                    sheet = nil
                    photosStatus = result ?? .notDetermined
                }
                .background(theme.background)
            case .feedback:
                NavigationStack {
                    FeedbackView(client: FeedbackClient(
                        userId: { account.userId },
                        insert: { body in try await account.submitFeedback(body) }
                    ))
                    .navigationTitle("Feedback")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Close") { sheet = nil } }
                    }
                }
            }
        }
    }

    // MARK: Premium

    @ViewBuilder private var premiumSection: some View {
        Section("Premium") {
            if billing.isPremium {
                LabeledContent("Status", value: "Active")
                Button("Manage subscription") { openSubscriptionSettings() }
            } else {
                Button("See plans") { openPaywall() }
                if billing.isConfigured && !billing.hasLoadedEntitlement {
                    Text("Checking your subscription...").font(theme.body(size: 12))
                }
            }
        }
    }

    // MARK: Account

    @ViewBuilder private var accountSection: some View {
        Section("Account") {
            if account.isRecoveringPassword {
                Text("Choose a new password").font(theme.body(size: 13))
                SecureField("New password", text: $newPassword).textContentType(.newPassword)
                Button("Save password") { run { try await account.updatePassword(newPassword) } }
                Button("Not now") { account.cancelPasswordRecovery() }
            } else if let userId = account.userId {
                Text("Signed in as \(userId)")
                    .font(theme.body(size: 13))
                    .foregroundStyle(theme.textMuted)
                Button("Sign out") { run { try await account.signOut() } }
                Button("Delete account", role: .destructive) {
                    Task {
                        // Capture the owner first: deleteAccount signs the user out.
                        let owner = account.userId
                        switch await account.deleteAccount() {
                        case .deleted:
                            // Fence first. A pull already in flight would otherwise
                            // write the deleted account's rows back into the store
                            // after they are removed.
                            do {
                                try await sync?.ownerChanged(nil)
                                if let owner { try store.deleteAll(owner: owner) }
                                message = "Account deleted."
                            } catch {
                                message = "Account deleted, but local cleanup failed. Restart the app."
                            }
                        case .notDeleted(let reason): message = reason
                        case .unknown: message = "Deletion status unknown. Try again."
                        }
                    }
                }
            } else {
                TextField("Email", text: $email)
                    .textContentType(.emailAddress)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                SecureField("Password", text: $password).textContentType(.password)
                Button("Sign in") { run { try await account.signIn(email: email, password: password) } }
                Button("Sign in with Apple") { run { try await account.signInWithApple() } }
            }
            if let text = message ?? account.linkError?.localizedDescription {
                Text(text).font(theme.body(size: 13)).foregroundStyle(theme.danger)
            }
        }
    }

    // MARK: Reminders

    @ViewBuilder private var remindersSection: some View {
        Section("Reminders") {
            LabeledContent("Permission", value: permissionText)
            switch permission {
            case .notDetermined:
                Button("Set up reminders") { sheet = .primer }
            case .denied:
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
            case .provisional, .authorized:
                Button("Schedule Monday at 19:00") { scheduleWeekly() }
                Button("Turn reminders off") { Task { _ = await Notify.cancel(ids: ["weekly-reminder"]) } }
            }
        }
    }

    private var permissionText: String {
        switch permission {
        case .notDetermined: return "Not asked yet"
        case .denied: return "Off in iOS Settings"
        case .provisional: return "Quiet delivery"
        case .authorized: return "On"
        }
    }

    private func scheduleWeekly() {
        Task {
            do {
                try await Notify.scheduleWeekly(
                    id: "weekly-reminder", title: "A weekly reminder",
                    body: "Take a moment for the thing you keep putting off.", weekday: .monday, hour: 19, minute: 0
                )
                message = "Scheduled for Monday at 19:00."
            } catch {
                message = "Could not schedule a reminder."
            }
        }
    }

    // MARK: Permissions

    @ViewBuilder private var permissionsSection: some View {
        Section("Permissions") {
            permissionRow("Camera", status: cameraStatus, target: .cameraPrimer)
            permissionRow("Photos", status: photosStatus, target: .photosPrimer)
        }
    }

    private func permissionRow(
        _ title: String, status: PermissionAuthorization, target: ActiveSheet
    ) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(permissionLabel(status))
                .font(theme.body(size: 13))
                .foregroundStyle(theme.textMuted)
            switch status {
            case .notDetermined:
                Button("Set up") { sheet = target }
            case .denied:
                // A second request cannot show the system prompt again, so send
                // the user to the only place that can change the answer.
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
            case .authorized, .limited:
                EmptyView()
            }
        }
    }

    private func permissionLabel(_ status: PermissionAuthorization) -> String {
        switch status {
        case .notDetermined: return "Not asked"
        case .authorized: return "On"
        case .limited: return "Limited"
        case .denied: return "Off in iOS Settings"
        }
    }

    // MARK: Security

    @ViewBuilder private var securitySection: some View {
        Section("Security") {
            Toggle(biometryLabel, isOn: $biometricUnlock)
                .disabled(!supportsBiometry)
            if !supportsBiometry {
                Text("Set up Face ID or Touch ID in iOS Settings to use the app lock.")
                    .font(theme.body(size: 12))
                    .foregroundStyle(theme.textMuted)
            }
        }
    }

    private var supportsBiometry: Bool {
        if case .none = biometry { return false }
        return true
    }

    private var biometryLabel: String {
        switch biometry {
        case .faceID: return "Require Face ID"
        case .touchID: return "Require Touch ID"
        case .opticID: return "Require Optic ID"
        case .none: return "Require app lock"
        }
    }

    private func refreshPermissions() async {
        permission = await Notify.permission()
        cameraStatus = await PermissionCenter.status(for: .camera)
        photosStatus = await PermissionCenter.status(for: .photos)
        biometry = BiometricLock(reason: "Unlock the app").available
        if !supportsBiometry { biometricUnlock = false }
    }

    // MARK: Privacy

    @ViewBuilder private var privacySection: some View {
        Section("Privacy") {
            Toggle("Share usage analytics", isOn: $analyticsConsent)
                .onChange(of: analyticsConsent) { _, granted in Telemetry.setConsent(granted) }
            ExportButton("Export my data") {
                let items = try store.fetchAll(Item.self)
                return try DataExport.writeCSV(header: ["id", "title"], rows: items.map { [$0.id, $0.title] }, name: "items")
            }
            if let appStoreURL {
                ShareLink(item: appStoreURL, message: Text("Try this app.")) {
                    Label("Share this app", systemImage: "square.and.arrow.up")
                }
            }
            Button("Send feedback") { sheet = .feedback }
        }
    }

    @ViewBuilder private var aboutSection: some View {
        Section("About") {
            LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")
            #if DEBUG
            Button("Developer") { openDeveloper() }
            #endif
        }
    }

    private func openSubscriptionSettings() {
        if let url = URL(string: "https://apps.apple.com/account/subscriptions") {
            openURL(url)
        }
    }

    private func run(_ action: @escaping () async throws -> Void) {
        Task {
            do {
                try await action()
                message = nil
            } catch {
                message = error.localizedDescription
            }
        }
    }
}
