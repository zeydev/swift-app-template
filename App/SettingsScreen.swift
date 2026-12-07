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

    @Environment(\.theme) private var theme
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    @AppStorage("analyticsConsent") private var analyticsConsent = false
    @State private var permission: NotifyPermission = .notDetermined
    @State private var sheet: ActiveSheet?
    @State private var email = ""
    @State private var password = ""
    @State private var newPassword = ""
    @State private var message: String?

    /// One sheet slot: two `.sheet` modifiers on the same view can drop one another.
    private enum ActiveSheet: String, Identifiable {
        case primer, feedback
        var id: String { rawValue }
    }

    var body: some View {
        Form {
            accountSection
            remindersSection
            privacySection
            aboutSection
        }
        .scrollContentBackground(.hidden)
        .background(theme.background)
        .task { permission = await Notify.permission() }
        .onChange(of: scenePhase) { _, phase in
            // The user may have changed permission in iOS Settings while away.
            guard phase == .active else { return }
            Task { permission = await Notify.permission() }
        }
        .sheet(item: $sheet) { which in
            switch which {
            case .primer:
                NotificationPrimer(title: "One nudge a week", message: "A quiet reminder at a time you choose.") { result in
                    sheet = nil
                    permission = result ?? .notDetermined
                    if result == .authorized || result == .provisional { scheduleWeekly() }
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

    // MARK: Privacy

    @ViewBuilder private var privacySection: some View {
        Section("Privacy") {
            Toggle("Share usage analytics", isOn: $analyticsConsent)
                .onChange(of: analyticsConsent) { _, granted in Telemetry.setConsent(granted) }
            ExportButton("Export my data") {
                let items = try store.fetchAll(Item.self)
                return try DataExport.writeCSV(header: ["id", "title"], rows: items.map { [$0.id, $0.title] }, name: "items")
            }
            Button("Send feedback") { sheet = .feedback }
        }
    }

    @ViewBuilder private var aboutSection: some View {
        Section("About") {
            LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")
            LabeledContent("Premium", value: billing.isPremium ? "Active" : "Free")
            if !billing.hasLoadedEntitlement {
                Text("Checking your subscription...").font(theme.body(size: 12))
            }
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
