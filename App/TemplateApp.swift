import AccountKit
import BillingKit
import DataKit
import DesignKit
import NotifyKit
import SharedStore
import SwiftUI
import TelemetryKit
import UXKit

/// Reads the contract keys that Info.plist fills in from Config.xcconfig.
struct AppConfig {
    let supabaseURL: URL
    let supabaseAnonKey: String
    let revenueCatAPIKey: String
    let postHogAPIKey: String
    let postHogHost: String
    let urlScheme: String
    let appGroupID: String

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
        let appGroup = required("AppGroupID")
        guard appGroup.hasPrefix("group."), appGroup.dropFirst(6).contains(".") else {
            fatalError("AppGroupID must look like group.com.example.app, not \(appGroup).")
        }
        return AppConfig(
            supabaseURL: url,
            supabaseAnonKey: required("SUPABASE_ANON_KEY"),
            revenueCatAPIKey: revenueCatKey,
            postHogAPIKey: optional("POSTHOG_API_KEY"),
            postHogHost: optional("POSTHOG_HOST"),
            urlScheme: required("APP_URL_SCHEME"),
            appGroupID: appGroup
        )
    }
}

@main
struct TemplateApp: App {
    @State private var account: AccountService
    @State private var billing: BillingService
    private let config: AppConfig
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
        self.config = config
        let store = Self.openStore()
        self.store = store
        self.sync = store.map { SyncEngine(client: account.client, store: $0, kinds: [Item.kind]) }
        Telemetry.configure(apiKey: config.postHogAPIKey, host: config.postHogHost)
        // The demo reads its choice from Settings. Call this from your own consent screen otherwise.
        Telemetry.setConsent(UserDefaults.standard.bool(forKey: "analyticsConsent"))
        Notify.installDelegate()
        RatingPrompt(ownerId: nil).recordLaunch()
        if let store, let items = try? store.fetchAll(Item.self) {
            Self.publishWidget(items, config: config)
        }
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
                            TabItem("Library", systemImage: "books.vertical"),
                            TabItem("Settings", systemImage: "gearshape"),
                        ],
                        selection: $tab
                    ) { index in
                        switch index {
                        case 0: LibraryScreen(
                            store: store,
                            sync: sync,
                            publishWidget: { items in Self.publishWidget(items, config: config) }
                        )
                        default: SettingsScreen(account: account, billing: billing, store: store, sync: sync)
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
            .onOpenURL { url in
                // The widget opens the Library tab. Auth links belong to AccountKit.
                if url.scheme == config.urlScheme && url.host == "library" {
                    tab = 0
                    return
                }
                Task { await account.handleOpenURL(url) }
            }
            .preferredColorScheme(.light)   // DefaultTheme is light only. Drop this when your theme supports dark mode.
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
                    try? await sync?.sync()
                    // A pull may have changed the rows while the app was away.
                    if let store, let items = try? store.fetchAll(Item.self) {
                        Self.publishWidget(items, config: config)
                    }
                }
            }
        }
    }

    /// The widget's data. Replace the fields with whatever the app needs to show.
    private static func publishWidget(_ items: [Item], config: AppConfig) {
        let snapshot = WidgetSnapshot(
            title: "Library",
            subtitle: items.isEmpty ? "Nothing saved yet" : "\(items.count) item\(items.count == 1 ? "" : "s")",
            symbol: "books.vertical",
            accentHex: "A33028",   // DefaultTheme accent
            url: URL(string: "\(config.urlScheme)://library"),
            rows: items.prefix(2).map { WidgetSnapshot.Row(id: $0.id, title: $0.title) },
            updatedAt: .now
        )
        do {
            try WidgetBridge.publish(snapshot, appGroup: config.appGroupID)
        } catch {
            #if DEBUG
            assertionFailure("Widget snapshot was not written. Check the App Group and AppGroupID: \(error)")
            #endif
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

private struct LibraryScreen: View {
    let store: LocalStore
    let sync: SyncEngine?
    let publishWidget: ([Item]) -> Void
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
        do {
            items = try store.fetchAll(Item.self)
            publishWidget(items)
        } catch {
            problem = "Could not read local data."
        }
    }
}

