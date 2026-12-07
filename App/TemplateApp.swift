import AccountKit
import BillingKit
import DataKit
import DesignKit
import SwiftUI
import TelemetryKit
import TimerActivityKit

/// Reads the contract keys that Info.plist fills in from Config.xcconfig.
struct AppConfig {
    let supabaseURL: URL
    let supabaseAnonKey: String
    let revenueCatAPIKey: String
    let postHogAPIKey: String
    let postHogHost: String
    let urlScheme: String

    static func load(from bundle: Bundle = .main) -> AppConfig {
        func raw(_ key: String) -> String {
            (bundle.object(forInfoDictionaryKey: key) as? String) ?? ""
        }
        func required(_ key: String) -> String {
            let v = raw(key)
            guard !v.isEmpty, !v.contains("$("), !v.contains("your-") else {
                fatalError("Info.plist key \(key) is missing or still the example value. Fill in App/Config.xcconfig.")
            }
            return v
        }
        // Empty analytics or billing keys mean "off", matching what the packages do.
        func optional(_ key: String) -> String {
            let v = raw(key)
            return v.contains("$(") || v.contains("your-") ? "" : v
        }

        let supaURL = required("SUPABASE_URL")
        guard let url = URL(string: supaURL), url.scheme == "https", url.host?.contains(".") == true else {
            fatalError("SUPABASE_URL is not a real https URL: \(supaURL)")
        }
        let revenueCatKey = optional("REVENUECAT_API_KEY")
        #if !DEBUG
        precondition(!revenueCatKey.hasPrefix("test_"), "Release builds must not use a RevenueCat test key.")
        #endif
        return AppConfig(
            supabaseURL: url,
            supabaseAnonKey: required("SUPABASE_ANON_KEY"),
            revenueCatAPIKey: revenueCatKey,
            postHogAPIKey: optional("POSTHOG_API_KEY"),
            postHogHost: optional("POSTHOG_HOST"),
            urlScheme: required("APP_URL_SCHEME")
        )
    }
}

/// One focus rep. Owns the Live Activity so the lock screen and the app agree.
@MainActor @Observable
final class FocusSession {
    private let activity = TimerActivityController()
    private(set) var startedAt: Date?
    private(set) var isPaused = false
    private(set) var pausedElapsed = 0
    private(set) var idleElapsed = 0
    private(set) var activityId: String?
    let targetSeconds = 25 * 60

    var isRunning: Bool { startedAt != nil }
    var isOpen: Bool { activityId != nil }

    var elapsed: Int {
        guard let startedAt, !isPaused else { return isPaused ? pausedElapsed : idleElapsed }
        return max(0, Int(Date().timeIntervalSince(startedAt)))
    }

    @discardableResult
    func start() async -> String? {
        startedAt = Date()
        isPaused = false
        pausedElapsed = 0
        idleElapsed = 0
        activityId = await activity.start(
            title: "Focus", accentHex: "#A33028", targetSeconds: targetSeconds
        )
        return activityId
    }

    func pause() async {
        guard isRunning, !isPaused else { return }
        pausedElapsed = elapsed
        isPaused = true
        await activity.pause()
    }

    func resume() async {
        guard isRunning, isPaused else { return }
        startedAt = Date().addingTimeInterval(-TimeInterval(pausedElapsed))
        isPaused = false
        await activity.resume()
    }

    func stop() async {
        idleElapsed = elapsed
        startedAt = nil
        isPaused = false
        pausedElapsed = 0
        activityId = nil
        await activity.end()
    }

    /// Replays lock-screen taps recorded while the app was not running.
    func applyPendingTaps() async {
        for tap in activity.drainPendingActions(for: activityId) {
            switch tap.kind {
            case .pause: await pause()
            case .resume: await resume()
            case .end: await stop()
            }
        }
    }
}

@main
struct TemplateApp: App {
    @State private var account: AccountService
    @State private var billing: BillingService
    @State private var focus = FocusSession()
    private let store: LocalStore?
    private let sync: SyncEngine?
    @State private var showIntro = true
    @State private var tab = 0

    init() {
        let config = AppConfig.load()
        let account = AccountService(config: AccountConfig(
            supabaseURL: config.supabaseURL, anonKey: config.supabaseAnonKey, urlScheme: config.urlScheme
        ))
        _account = State(initialValue: account)
        _billing = State(initialValue: BillingService(apiKey: config.revenueCatAPIKey))
        let store = Self.openStore()
        self.store = store
        self.sync = store.map { SyncEngine(client: account.client, store: $0, kinds: [Item.kind]) }
        Telemetry.configure(apiKey: config.postHogAPIKey, host: config.postHogHost)
        // The demo never opts in. Call this from your own consent screen.
        Telemetry.setConsent(UserDefaults.standard.bool(forKey: "analyticsConsent"))
    }

    /// Opens the local database, moving a corrupt file aside once instead of
    /// crashing on every launch.
    private static func openStore() -> LocalStore? {
        let url = URL.applicationSupportDirectory.appending(path: "app.sqlite")
        try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        if let store = try? LocalStore(path: url.path) { return store }
        let aside = url.appendingPathExtension("corrupt")
        try? FileManager.default.removeItem(at: aside)
        try? FileManager.default.moveItem(at: url, to: aside)
        return try? LocalStore(path: url.path)
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                if let store {
                    SlidingTabShell(
                        tabs: [
                            TabItem("Focus", systemImage: "timer"),
                            TabItem("Library", systemImage: "books.vertical"),
                            TabItem("Profile", systemImage: "person.crop.circle"),
                        ],
                        selection: $tab
                    ) { index in
                        switch index {
                        case 0: RepScreen(session: focus)
                        case 1: LibraryScreen(store: store, sync: sync)
                        default: ProfileView(account: account)
                        }
                    }
                } else {
                    Text("Local data could not be opened.").padding()
                }
                if showIntro {
                    LaunchIntro(wordmark: "Template", isReady: true, onFinished: { showIntro = false }) {
                        Image(systemName: "app.fill").resizable().scaledToFit()
                    }
                }
            }
            .onOpenURL { url in Task { await account.handleOpenURL(url) } }
            .onChange(of: account.userId, initial: true) { _, userId in
                // The restore pass emits nil before the stored session lands.
                if account.isRestoringSession && userId == nil { return }
                Telemetry.identify(userId: userId)
                Task {
                    // Last writer wins: a stale task must not re-own the store.
                    guard account.userId == userId else { return }
                    await billing.identify(userId: userId)
                    guard account.userId == userId else { return }
                    try? await sync?.ownerChanged(userId)
                }
            }
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active else { return }
                Task {
                    await focus.applyPendingTaps()
                    try? await sync?.sync()
                }
            }
        }
    }

    @Environment(\.scenePhase) private var scenePhase
}

/// Example synced type. Matches the items table in supabase/migrations. Copy it for each new type.
struct Item: SyncRecord {
    static let kind = "items"
    let id: String
    var title: String
}

private struct RepScreen: View {
    let session: FocusSession
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 20) {
            Text(session.isRunning ? "Focus rep" : "Ready")
                .font(theme.display(size: 26))
                .foregroundStyle(theme.text)
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                Text(session.isRunning ? formatRemaining(session.targetSeconds - session.elapsed) : "25:00")
                    .font(.system(size: 54, weight: .medium, design: .monospaced))
                    .foregroundStyle(session.isPaused ? theme.textMuted : theme.text)
                    .monospacedDigit()
            }
            if session.isRunning {
                HStack(spacing: 12) {
                    Button(session.isPaused ? "Resume" : "Pause") {
                        Task {
                            if session.isPaused { await session.resume() } else { await session.pause() }
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    Button("End") { Task { await session.stop() } }
                        .buttonStyle(SecondaryButtonStyle())
                }
            } else {
                Button("Start rep") { Task { await session.start() } }
                    .buttonStyle(PrimaryButtonStyle())
            }
            Text(session.isOpen ? "Live Activity running" : "No Live Activity")
                .font(theme.body(size: 12))
                .foregroundStyle(theme.textMuted)
        }
        .padding(24)
    }
}

private struct LibraryScreen: View {
    let store: LocalStore
    let sync: SyncEngine?
    @Environment(\.theme) private var theme
    @State private var items: [Item] = []
    @State private var draft = ""
    @State private var problem: String?

    var body: some View {
        VStack(spacing: 12) {
            Text("Local-first list").font(theme.display(size: 24)).foregroundStyle(theme.text)
            HStack {
                TextField("New item", text: $draft)
                    .textFieldStyle(.roundedBorder)
                Button("Add") { add() }.buttonStyle(PrimaryButtonStyle())
                    .frame(width: 90)
                    .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            List(items, id: \.id) { item in
                HStack {
                    Text(item.title).foregroundStyle(theme.text)
                    Spacer()
                    Button("Delete", role: .destructive) { remove(item) }
                }
            }
            .scrollContentBackground(.hidden)
            if let problem {
                Text(problem).font(theme.body(size: 12)).foregroundStyle(theme.danger)
            }
        }
        .padding(16)
        .background(theme.background)
        .task { reload() }
    }

    private func add() {
        let title = draft.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else { return }
        do {
            try store.save(Item(id: UUID().uuidString.lowercased(), title: title))
            draft = ""
            problem = nil
            reload()
            Task { await sync?.scheduleSync() }
        } catch {
            problem = "Could not save."
        }
    }

    private func remove(_ item: Item) {
        do {
            try store.delete(Item.self, id: item.id)
            problem = nil
            reload()
            Task { await sync?.scheduleSync() }
        } catch {
            problem = "Could not delete."
        }
    }

    private func reload() {
        do { items = try store.fetchAll(Item.self) } catch { problem = "Could not read local data." }
    }
}

private struct ProfileView: View {
    let account: AccountService
    @Environment(\.theme) private var theme
    @State private var email = ""
    @State private var password = ""
    @State private var newPassword = ""
    @State private var message: String?

    var body: some View {
        VStack(spacing: 12) {
            if account.isRecoveringPassword {
                Text("Choose a new password").font(theme.display(size: 22))
                SecureField("New password", text: $newPassword).textContentType(.newPassword)
                Button("Save password") { run { try await account.updatePassword(newPassword) } }
                    .buttonStyle(PrimaryButtonStyle())
                Button("Not now") { account.cancelPasswordRecovery() }
                    .buttonStyle(SecondaryButtonStyle())
            } else if let userId = account.userId {
                Text("Signed in as \(userId)").font(theme.body(size: 13)).foregroundStyle(theme.textMuted)
                Button("Sign out") { run { try await account.signOut() } }
                    .buttonStyle(SecondaryButtonStyle())
                Button("Delete account", role: .destructive) {
                    Task {
                        switch await account.deleteAccount() {
                        case .deleted: message = "Account deleted."
                        case .notDeleted(let reason): message = reason
                        case .unknown: message = "Deletion status unknown. Try again."
                        }
                    }
                }
                .buttonStyle(SecondaryButtonStyle())
            } else {
                TextField("Email", text: $email)
                    .textContentType(.emailAddress)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                SecureField("Password", text: $password).textContentType(.password)
                Button("Sign in") { run { try await account.signIn(email: email, password: password) } }
                    .buttonStyle(PrimaryButtonStyle())
                Button("Sign in with Apple") { run { try await account.signInWithApple() } }
                    .buttonStyle(SecondaryButtonStyle())
            }
            if let text = message ?? account.linkError?.localizedDescription {
                Text(text).font(theme.body(size: 13)).foregroundStyle(theme.danger)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(24)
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
