import Foundation

/// Stored per owner. A different signed-in user starts from a fresh state.
public struct RatingState: Codable, Equatable, Sendable {
    public var installedAt: Date
    public var launchCount: Int = 0
    public var askDates: [Date] = []
    public var askedVersions: Set<String> = []
    public init(installedAt: Date) { self.installedAt = installedAt }
}

public struct RatingPolicy: Sendable {
    public var minDaysSinceInstall = 7
    public var minDaysBetweenAsks = 120   // iOS shows at most 3 a year; spread them out
    public var maxAsksPerYear = 3
    public init() {}
}

public enum RatingEligibility {
    /// Pure gate. Call only after the app reports a positive moment.
    public static func isEligible(_ s: RatingState, policy: RatingPolicy = .init(),
                                  appVersion: String, now: Date = .now) -> Bool {
        let day: TimeInterval = 86_400
        if s.launchCount <= 1 { return false }                       // never on first session
        if s.askedVersions.contains(appVersion) { return false }     // once per version
        if now.timeIntervalSince(s.installedAt) < Double(policy.minDaysSinceInstall) * day { return false }
        if let last = s.askDates.max(),
           now.timeIntervalSince(last) < Double(policy.minDaysBetweenAsks) * day { return false }
        let yearAgo = now.addingTimeInterval(-365 * day)
        return s.askDates.filter { $0 > yearAgo }.count < policy.maxAsksPerYear
    }
}

/// Owner-bound rating state in UserDefaults.
///
///     @Environment(\.requestReview) private var requestReview   // StoreKit, iOS 16+
///     if rating.positiveMoment(appVersion: version) { requestReview() }
///
/// Never wire `requestReview` to a button. For a "Rate on App Store" row use `writeReviewURL`.
@MainActor
public final class RatingPrompt {
    private let defaults: UserDefaults
    private let policy: RatingPolicy
    private var ownerId: String?

    public init(ownerId: String?, policy: RatingPolicy = .init(), defaults: UserDefaults = .standard) {
        self.ownerId = ownerId; self.policy = policy; self.defaults = defaults
    }

    /// Call when the signed-in user changes. Nil is the guest owner.
    public func ownerChanged(_ id: String?) { ownerId = id }

    /// Call once per cold launch.
    public func recordLaunch(now: Date = .now) {
        var s = load(now: now); s.launchCount += 1; save(s)
    }

    /// True when the caller should call `requestReview()` now. Records the ask.
    // ponytail: records before the call; iOS gives no signal that a dialog actually showed.
    public func positiveMoment(appVersion: String, now: Date = .now) -> Bool {
        var s = load(now: now)
        guard RatingEligibility.isEligible(s, policy: policy, appVersion: appVersion, now: now) else { return false }
        s.askDates.append(now); s.askedVersions.insert(appVersion); save(s)
        return true
    }

    /// Opens the write-review page directly and never spends a system prompt.
    /// Pass the numeric App Store Connect app id ({{ASC_APP_ID}}), not the bundle id.
    public nonisolated static func writeReviewURL(appId: String) -> URL? {
        URL(string: "itms-apps://itunes.apple.com/app/id\(appId)?action=write-review")
    }

    private var key: String { "uxkit.rating.\(ownerId ?? "guest")" }

    private func load(now: Date) -> RatingState {
        guard let data = defaults.data(forKey: key),
              let s = try? JSONDecoder().decode(RatingState.self, from: data) else { return RatingState(installedAt: now) }
        return s
    }

    private func save(_ s: RatingState) {
        if let data = try? JSONEncoder().encode(s) { defaults.set(data, forKey: key) }
    }
}
