import DesignKit
import SwiftUI

struct WhatsNewItem: Identifiable, Sendable {
    let id: String
    let symbol: String
    let title: String
    let detail: String

    init(id: String, symbol: String, title: String, detail: String) {
        self.id = id
        self.symbol = symbol
        self.title = title
        self.detail = detail
    }
}

/// Shows the release notes once per version, and never on a first launch.
enum WhatsNewGate {
    static let key = "whatsNewSeenVersion"

    static func shouldShow(current: String, defaults: UserDefaults = .standard) -> Bool {
        guard !current.isEmpty, let seen = defaults.string(forKey: key) else { return false }
        return seen != current
    }

    static func markSeen(_ version: String, defaults: UserDefaults = .standard) {
        guard !version.isEmpty else { return }
        defaults.set(version, forKey: key)
    }

    /// Marks the sheet unseen. An empty string differs from any real version, so
    /// the sheet shows on the next launch. Removing the key would read as a
    /// first launch, which `shouldShow` deliberately ignores.
    static func reset(defaults: UserDefaults = .standard) {
        defaults.set("", forKey: key)
    }
}

struct WhatsNewScreen: View {
    let version: String
    let items: [WhatsNewItem]
    let onDone: () -> Void

    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("What's new")
                        .font(theme.display(size: 30))
                        .foregroundStyle(theme.text)
                    Text("Version \(version)")
                        .font(theme.body(size: 13))
                        .foregroundStyle(theme.textMuted)
                }
                Spacer()
                Image(systemName: "sparkles")
                    .font(.title2)
                    .foregroundStyle(theme.accent)
                    .accessibilityHidden(true)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(items) { item in
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: item.symbol)
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(theme.accent)
                                .frame(width: 26, alignment: .center)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.title)
                                    .font(theme.body(size: 16).weight(.semibold))
                                    .foregroundStyle(theme.text)
                                Text(item.detail)
                                    .font(theme.body(size: 13))
                                    .foregroundStyle(theme.textMuted)
                            }
                        }
                    }
                }
                .padding(.vertical, 4)
            }

            Button("Continue", action: onDone)
                .buttonStyle(PrimaryButtonStyle())
        }
        .padding(24)
        .background(theme.background.ignoresSafeArea())
    }
}
