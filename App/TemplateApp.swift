import AccountKit
import BillingKit
import DataKit
import DesignKit
import SwiftUI
import TelemetryKit

/// Reads the contract keys that Info.plist fills in from Config.xcconfig.
struct AppConfig {
    let supabaseURL: URL
    let supabaseAnonKey: String
    let revenueCatAPIKey: String
    let postHogAPIKey: String
    let postHogHost: String
    let urlScheme: String

    static func load(from bundle: Bundle = .main) -> AppConfig {
        func value(_ key: String) -> String {
            guard let v = bundle.object(forInfoDictionaryKey: key) as? String, !v.isEmpty else {
                fatalError("Missing Info.plist key \(key). Copy Config.example.xcconfig to Config.xcconfig.")
            }
            return v
        }
        let revenueCatKey = value("REVENUECAT_API_KEY")
        #if !DEBUG
        precondition(!revenueCatKey.hasPrefix("test_"), "Release builds must not use a RevenueCat test key.")
        #endif
        guard let url = URL(string: value("SUPABASE_URL")) else { fatalError("SUPABASE_URL is not a URL.") }
        return AppConfig(
            supabaseURL: url,
            supabaseAnonKey: value("SUPABASE_ANON_KEY"),
            revenueCatAPIKey: revenueCatKey,
            postHogAPIKey: value("POSTHOG_API_KEY"),
            postHogHost: value("POSTHOG_HOST"),
            urlScheme: value("APP_URL_SCHEME")
        )
    }
}

@main
struct TemplateApp: App {
    @State private var account: AccountService
    @State private var billing: BillingService
    private let store: LocalStore
    private let sync: SyncEngine
    @State private var showIntro = true
    @State private var tab = 0

    init() {
        let config = AppConfig.load()
        let account = AccountService(config: AccountConfig(
            supabaseURL: config.supabaseURL, anonKey: config.supabaseAnonKey, urlScheme: config.urlScheme
        ))
        _account = State(initialValue: account)
        _billing = State(initialValue: BillingService(apiKey: config.revenueCatAPIKey))
        let dbURL = URL.applicationSupportDirectory.appending(path: "app.sqlite")
        try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        // ponytail: a broken local database is fatal here; add a recovery screen if that ever happens in the field.
        store = try! LocalStore(path: dbURL.path)
        sync = SyncEngine(client: account.client, store: store, kinds: [Item.kind])
        Telemetry.configure(apiKey: config.postHogAPIKey, host: config.postHogHost)
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                SlidingTabShell(
                    tabs: [
                        TabItem("Home", systemImage: "house"),
                        TabItem("Library", systemImage: "books.vertical"),
                        TabItem("Profile", systemImage: "person.crop.circle"),
                    ],
                    selection: $tab
                ) { index in
                    switch index {
                    case 0: Placeholder(title: "Home")
                    case 1: Placeholder(title: "Library")
                    default: ProfileView(account: account)
                    }
                }
                if showIntro {
                    // ponytail: isReady is true at once; gate it on real startup work (session restore) when there is some.
                    LaunchIntro(wordmark: "Template", isReady: true, onFinished: { showIntro = false }) {
                        Image(systemName: "app.fill").resizable().scaledToFit()
                    }
                }
            }
            .onOpenURL { url in Task { await account.handleOpenURL(url) } }
            .onChange(of: account.userId, initial: true) { _, userId in
                Task { await billing.identify(userId: userId) }
                Telemetry.identify(userId: userId)
                Task { try? await sync.ownerChanged(userId) }
            }
        }
    }
}

/// Example synced type. Matches the items table in supabase/migrations. Copy it for each new type.
struct Item: SyncRecord {
    static let kind = "items"
    let id: String
    var title: String
}

private struct Placeholder: View {
    let title: String
    @Environment(\.theme) private var theme

    var body: some View {
        Text(title)
            .font(theme.display(size: 28))
            .foregroundStyle(theme.text)
    }
}

private struct ProfileView: View {
    let account: AccountService
    @Environment(\.theme) private var theme
    @State private var email = ""
    @State private var password = ""
    @State private var message: String?

    var body: some View {
        VStack(spacing: 12) {
            if let userId = account.userId {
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
            if let message {
                Text(message).font(theme.body(size: 13)).foregroundStyle(theme.danger)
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
