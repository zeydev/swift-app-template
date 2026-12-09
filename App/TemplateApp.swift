import AccountKit
import AppConfigKit
import BillingKit
import DataKit
import DesignKit
import NotifyKit
import SharedStore
import ShellKit
import SwiftUI
import TelemetryKit
import UXKit

@main
struct TemplateApp: App {
    @UIApplicationDelegateAdaptor(PushAppDelegate.self) private var pushDelegate

    @State private var account: AccountService
    @State private var billing: BillingService
    private let config: AppConfig
    private let store: LocalStore?
    private let sync: SyncEngine?
    @State private var router = Router()
    @State private var network = NetworkMonitor()
    @State private var showIntro = true
    @State private var showOnboarding: Bool
    @State private var sheet: ActiveSheet?
    @AppStorage("requireBiometricUnlock") private var biometricUnlock = false

    private enum ActiveSheet: String, Identifiable {
        case paywall, whatsNew, developer
        var id: String { rawValue }
    }

    init() {
        let config: AppConfig
        do {
            config = try AppConfig.load()
        } catch {
            fatalError("App configuration: \(error.localizedDescription)")
        }
        let account = AccountService(config: AccountConfig(
            supabaseURL: config.supabaseURL, anonKey: config.supabaseAnonKey, urlScheme: config.urlScheme
        ))
        _account = State(initialValue: account)
        _billing = State(initialValue: BillingService(apiKey: config.revenueCatAPIKey))
        self.config = config

        let store = Self.openStore()
        self.store = store
        self.sync = store.map { SyncEngine(client: account.client, store: $0, kinds: [Item.kind]) }

        let consent = ConsentGate()
        let onboarding = !consent.hasAccepted
        _showOnboarding = State(initialValue: onboarding)
        let needsWhatsNew = !onboarding && WhatsNewGate.shouldShow(current: Self.version)
        _sheet = State(initialValue: needsWhatsNew ? .whatsNew : nil)

        Telemetry.configure(apiKey: config.postHogAPIKey, host: config.postHogHost)
        // Analytics is a separate choice, but it cannot take effect before the
        // legal gate. A toggle left on during an abandoned onboarding stays off.
        Telemetry.setConsent(consent.hasAccepted && UserDefaults.standard.bool(forKey: "analyticsConsent"))
        Notify.installDelegate()
        RatingPrompt(ownerId: nil).recordLaunch()
        CrashReporter.start()

        if let store, let items = try? store.fetchAll(Item.self) {
            Self.publishWidget(items, config: config)
        }
    }

    /// Opens the local database, moving a corrupt file aside once instead of
    /// crashing on every launch. Any throw from LocalStore is treated as
    /// corruption, so a migration or IO failure still opens an empty store.
    private enum StoreOpenError: Error { case couldNotOpen }

    private static func openStore() -> LocalStore? {
        let url = URL.applicationSupportDirectory.appending(path: "app.sqlite")
        try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        do {
            return try LocalStore(path: url.path)
        } catch {
            let aside = url.appendingPathExtension("corrupt")
            do {
                try FileManager.default.removeItem(at: aside)
                try FileManager.default.moveItem(at: url, to: aside)
            } catch {
                // Move failed. Retry once in place rather than losing the data.
                return try? LocalStore(path: url.path)
            }
            return try? LocalStore(path: url.path)
        }
        .flatMap { $0 }
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                content
                if showIntro {
                    LaunchIntro(wordmark: "Template", isReady: true, onFinished: { showIntro = false }) {
                        Image(systemName: "app.fill").resizable().scaledToFit()
                    }
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                if !showIntro {
                    NetworkBanner(monitor: network)
                }
            }
            .onOpenURL { url in
                if router.handle(url, scheme: config.urlScheme) { return }
                Task { await account.handleOpenURL(url) }
            }
            .onChange(of: router.showsPaywall) { _, wants in
                guard wants else { return }
                router.showsPaywall = false
                sheet = .paywall
            }
            .preferredColorScheme(.light)   // DefaultTheme is light only. Drop this when your theme supports dark mode.
            .fullScreenCover(isPresented: $showOnboarding) {
                OnboardingScreen(
                    privacyURL: config.privacyPolicyURL,
                    termsURL: config.termsOfServiceURL
                ) {
                    WhatsNewGate.markSeen(Self.version)
                    showOnboarding = false
                }
            }
            .sheet(item: $sheet) { which in
                switch which {
                case .paywall:
                    PaywallScreen(
                        billing: billing,
                        privacyURL: config.privacyPolicyURL,
                        termsURL: config.termsOfServiceURL
                    ) { sheet = nil }
                case .whatsNew:
                    WhatsNewScreen(version: Self.version, items: Self.whatsNewItems) {
                        WhatsNewGate.markSeen(Self.version)
                        sheet = nil
                    }
                case .developer:
                    DeveloperMenu(environment: environment) { sheet = .paywall }
                }
            }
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
            .task { network.start() }
        }
    }

    @ViewBuilder private var content: some View {
        if let store {
            let shell = SlidingTabShell(
                tabs: [
                    TabItem("Library", systemImage: "books.vertical"),
                    TabItem("Settings", systemImage: "gearshape"),
                ],
                selection: Binding(get: { router.tab }, set: { router.tab = $0 })
            ) { index in
                switch index {
                case 0: LibraryScreen(
                    store: store,
                    sync: sync,
                    publishWidget: { items in Self.publishWidget(items, config: config) }
                )
                default: SettingsScreen(
                    account: account,
                    billing: billing,
                    store: store,
                    sync: sync,
                    appStoreURL: config.appStoreURL,
                    openPaywall: { sheet = .paywall },
                    openDeveloper: { sheet = .developer }
                )
                }
            }

            if biometricUnlock {
                BiometricGate(reason: "Unlock the app") { shell }
            } else {
                shell
            }
        } else {
            Text("Local data could not be opened.").padding()
        }
    }

    // The gate owns the availability check, so the parent does not call
    // LocalAuthentication on every body pass.
    private var environment: AppEnvironment {
        AppEnvironment(
            config: config,
            account: account,
            billing: billing,
            store: store,
            sync: sync,
            router: router,
            network: network
        )
    }

    private static var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }

    /// Shown once per version bump. Edit the list when you ship.
    private static var whatsNewItems: [WhatsNewItem] {
        [
            WhatsNewItem(id: "onboarding", symbol: "sparkles", title: "A real first run",
                         detail: "Onboarding, a versioned consent gate and links to your policies."),
            WhatsNewItem(id: "paywall", symbol: "creditcard", title: "A paywall that sells",
                         detail: "RevenueCat plans, trial eligibility, restore and a premium state."),
            WhatsNewItem(id: "widget", symbol: "square.grid.2x2", title: "Widget layouts",
                         detail: "Compact and detailed layouts, configurable from the widget gallery."),
            WhatsNewItem(id: "stability", symbol: "heart.text.square", title: "Crash reports",
                         detail: "MetricKit diagnostics reach analytics only after consent."),
        ]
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
