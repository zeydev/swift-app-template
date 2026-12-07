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
        let suite = suiteName.flatMap { UserDefaults(suiteName: $0) }
        // Without the App Group the queue still works inside one process, but a tap
        // taken in the widget never reaches the app. Failing loudly here beats a
        // durable-queue guarantee that is silently false.
        if suiteName == nil {
            assertionFailure("TimerAppGroup missing from Info.plist; lock-screen taps will not cross processes.")
        }
        isShared = suite != nil
        defaults = suite ?? .standard
    }

    /// False when the App Group suite was unavailable and the queue fell back to
    /// `UserDefaults.standard`, which is per process.
    public let isShared: Bool

    public func record(_ action: PendingTimerAction) {
        lock.lock(); defer { lock.unlock() }
        save(Self.appending(action, to: load()))
    }

    /// Returns and removes every queued tap for `activityId`, oldest first.
    /// Taps for other activities stay in the queue: those sessions may still be
    /// recoverable, and wiping them loses a real lock-screen tap.
    public func drain(activityId: String?) -> [PendingTimerAction] {
        lock.lock(); defer { lock.unlock() }
        guard let activityId else { return [] }
        let all = load()
        let matching = all.filter { $0.activityId == activityId }
        if !matching.isEmpty { save(all.filter { $0.activityId != activityId }) }
        return matching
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
