import Foundation

/// Versioned legal acceptance.
///
/// Bump `version` when the terms change, and every user sees the gate again
/// instead of carrying an old acceptance forward. Analytics consent is a
/// separate choice, stored under `analyticsConsent`.
struct ConsentGate {
    static let version = "1"
    private static let key = "legalConsentVersion"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var hasAccepted: Bool {
        defaults.string(forKey: Self.key) == Self.version
    }

    func accept() {
        defaults.set(Self.version, forKey: Self.key)
    }

    func reset() {
        defaults.removeObject(forKey: Self.key)
    }
}
