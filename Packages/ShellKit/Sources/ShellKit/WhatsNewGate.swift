import Foundation

/// Shows the release notes once per version, and never on a first launch.
public enum WhatsNewGate {
    static let key = "whatsNewSeenVersion"

    public static func shouldShow(current: String, defaults: UserDefaults = .standard) -> Bool {
        guard !current.isEmpty, let seen = defaults.string(forKey: key) else { return false }
        return seen != current
    }

    public static func markSeen(_ version: String, defaults: UserDefaults = .standard) {
        guard !version.isEmpty else { return }
        defaults.set(version, forKey: key)
    }

    /// Marks the sheet unseen. An empty string differs from any real version, so
    /// the sheet shows on the next launch. Removing the key would read as a
    /// first launch, which `shouldShow` deliberately ignores.
    public static func reset(defaults: UserDefaults = .standard) {
        defaults.set("", forKey: key)
    }
}
