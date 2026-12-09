import AppConfigKit
import BillingKit
import DesignKit
import NotifyKit
import SharedStore
import ShellKit
import SwiftUI

/// Switches that make the awkward states reachable without deleting the app.
/// Settings shows the entry point in debug builds only. It never changes
/// entitlement truth: premium stays whatever RevenueCat reported, and the
/// paywall is the only way to buy.
struct DeveloperMenu: View {
    let environment: AppEnvironment
    let openPaywall: () -> Void

    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @AppStorage("analyticsConsent") private var analyticsConsent = false

    @State private var widgetSummary = "None"
    @State private var note: String?

    private var config: AppConfig { environment.config }
    private var billing: BillingService { environment.billing }

    var body: some View {
        NavigationStack {
            Form {
                Section("One-time screens") {
                    Button("Show onboarding again") {
                        ConsentGate().reset()
                        note = "Onboarding shows on the next launch."
                    }
                    Button("Show What's New again") {
                        WhatsNewGate.reset()
                        note = "What's New shows on the next launch."
                    }
                }

                Section("Widget") {
                    LabeledContent("Snapshot", value: widgetSummary)
                    Button("Clear widget snapshot") {
                        WidgetBridge.clear(appGroup: config.appGroupID)
                        refreshWidget()
                    }
                }

                Section("Paywall") {
                    Button("Open paywall", action: openPaywall)
                    LabeledContent("Premium", value: billing.isPremium ? "Active" : "Free")
                    LabeledContent("Entitlement loaded", value: billing.hasLoadedEntitlement ? "Yes" : "No")
                    LabeledContent("Plans", value: "\(billing.packages.count)")
                }

                Section("Push") {
                    LabeledContent("Token", value: PushRegistrar.shared.token == nil ? "None" : "Registered")
                    if let error = PushRegistrar.shared.lastError {
                        Text(error).foregroundStyle(theme.danger)
                    }
                    Button("Register now") {
                        Task { _ = await PushRegistrar.shared.register() }
                    }
                }

                Section("Configuration") {
                    LabeledContent("Supabase", value: config.supabaseURL.host() ?? "Invalid")
                    LabeledContent("App Group", value: config.appGroupID)
                    LabeledContent("URL scheme", value: config.urlScheme)
                    LabeledContent("Analytics", value: analyticsConsent ? "On" : "Off")
                    LabeledContent("Network", value: environment.network.isOnline ? "Online" : "Offline")
                    LabeledContent("Build", value: buildLabel)
                }

                if let note {
                    Section {
                        Text(note).font(theme.body(size: 13)).foregroundStyle(theme.textMuted)
                    }
                }
            }
            .navigationTitle("Developer")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear(perform: refreshWidget)
        }
    }

    private var buildLabel: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }

    private func refreshWidget() {
        let snapshot = SharedStore(appGroup: config.appGroupID)?.read()
        widgetSummary = snapshot.map { "\($0.title), \($0.rows.count) row(s)" } ?? "None"
    }
}
