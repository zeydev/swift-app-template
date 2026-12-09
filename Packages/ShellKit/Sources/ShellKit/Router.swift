import Foundation
import Observation

enum AppRoute: Equatable, Sendable {
    case library
    case paywall
}

/// One place that turns a URL into app state. Auth callbacks are not routes: they
/// belong to AccountKit and are forwarded there only after this returns false.
@MainActor
@Observable
public final class Router {
    public var tab = 0
    public var showsPaywall = false

    public init() {}

    /// Returns true when the URL belonged to the app.
    @discardableResult
    public func handle(_ url: URL, scheme: String) -> Bool {
        guard let route = Self.route(for: url, scheme: scheme) else { return false }
        switch route {
        case .library:
            tab = 0
        case .paywall:
            showsPaywall = true
        }
        return true
    }

    /// Pure, so it can be tested without a view. Schemes are case-insensitive,
    /// matching how `AuthCallbackKind.detect` reads them.
    static func route(for url: URL, scheme: String) -> AppRoute? {
        guard url.scheme?.lowercased() == scheme.lowercased() else { return nil }
        switch url.host?.lowercased() {
        case "library": return .library
        case "premium", "paywall": return .paywall
        default: return nil
        }
    }
}
