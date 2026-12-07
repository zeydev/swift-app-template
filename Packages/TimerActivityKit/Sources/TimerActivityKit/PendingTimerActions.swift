import Foundation

/// One lock-screen tap. activityId keeps a tap from leaking into a later,
/// unrelated session; `at` is when the button was tapped, so a cold relaunch
/// can credit time up to that moment instead of whenever the app reads it.
public struct PendingTimerAction: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case pause, resume, end }
    public let kind: Kind
    public let activityId: String
    public let at: Date

    public init(kind: Kind, activityId: String, at: Date = Date()) {
        self.kind = kind
        self.activityId = activityId
        self.at = at
    }
}

/// An ordered queue, not a single slot: tapping Pause then Resume before the
/// app relaunches must keep both, oldest first. Capped so a process that never
/// returns cannot grow it without limit.
///
/// Stored in the App Group suite named by the `TimerAppGroup` Info.plist key
/// (set it in both the app and widget Info.plist). Falls back to
/// UserDefaults.standard, which works only while intents run in the app process.
public final class PendingTimerActionQueue: @unchecked Sendable {
    public static let maxCount = 8
    public static let shared = PendingTimerActionQueue(
        suiteName: Bundle.main.object(forInfoDictionaryKey: "TimerAppGroup") as? String
    )

    private let defaults: UserDefaults
    private let key = "timerActivityKit.pendingActions"
    // ponytail: in-process lock only. Two processes writing the App Group at the
    // same instant could race; add a file lock if that ever shows up.
    private let lock = NSLock()

    public init(suiteName: String?) {
        defaults = suiteName.flatMap { UserDefaults(suiteName: $0) } ?? .standard
    }

    public func record(_ action: PendingTimerAction) {
        lock.lock(); defer { lock.unlock() }
        save(Self.appending(action, to: load()))
    }

    /// Returns and clears every queued tap for `activityId`, oldest first.
    /// Taps for any other activity are stale (their session ended) and dropped.
    public func drain(activityId: String?) -> [PendingTimerAction] {
        lock.lock(); defer { lock.unlock() }
        let all = load()
        save([])
        guard let activityId else { return [] }
        return all.filter { $0.activityId == activityId }
    }

    /// Drops queued taps for an activity that is being ended.
    public func discard(activityId: String) {
        lock.lock(); defer { lock.unlock() }
        let all = load()
        let rest = all.filter { $0.activityId != activityId }
        if rest.count != all.count { save(rest) }
    }

    static func appending(_ action: PendingTimerAction, to queue: [PendingTimerAction]) -> [PendingTimerAction] {
        Array((queue + [action]).suffix(maxCount))
    }

    private func load() -> [PendingTimerAction] {
        guard let data = defaults.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([PendingTimerAction].self, from: data)) ?? []
    }

    private func save(_ queue: [PendingTimerAction]) {
        if queue.isEmpty {
            defaults.removeObject(forKey: key)
        } else if let data = try? JSONEncoder().encode(queue) {
            defaults.set(data, forKey: key)
        }
    }
}
