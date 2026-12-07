import ActivityKit
import Foundation

/// Serializes every content push for a given activity so concurrent sources
/// (app calls and lock-screen intent taps, which run in the app process) can
/// never land out of call order. Spawning a detached Task per update let
/// whichever finished last win, even when it was the older call, e.g. a
/// lock-screen pause silently reverted by a stale resync queued before it.
public actor ActivityUpdateSerializer {
    public static let shared = ActivityUpdateSerializer()
    private var chains: [String: Task<Void, Never>] = [:]
    private var states: [String: TimerActivityAttributes.ContentState] = [:]

    @discardableResult
    public func enqueue(activityId: String, _ work: @escaping @Sendable () async -> Void) -> Task<Void, Never> {
        let previous = chains[activityId]
        let task = Task {
            _ = await previous?.value
            await work()
        }
        chains[activityId] = task
        return task
    }

    /// The last state this process pushed, which is newer than
    /// `activity.content.state` until the system accepts the update.
    func current(_ activityId: String, fallback: TimerActivityAttributes.ContentState) -> TimerActivityAttributes.ContentState {
        states[activityId] ?? fallback
    }

    func store(_ state: TimerActivityAttributes.ContentState, for activityId: String) {
        states[activityId] = state
    }

    /// Applies a read-modify-write inside the chain. Reading the system's copy
    /// before an in-flight update lands would let a pause followed by a resume
    /// see the pre-pause state and silently do nothing.
    func mutate(
        activityId: String,
        fallback: TimerActivityAttributes.ContentState,
        _ change: @escaping @Sendable (inout TimerActivityAttributes.ContentState) -> Void
    ) async {
        let before = current(activityId, fallback: fallback)
        await enqueue(activityId: activityId) {
            var state = await self.current(activityId, fallback: before)
            change(&state)
            await self.store(state, for: activityId)
            if let activity = TimerActivityOps.running(activityId) {
                let content = ActivityContent(state: state, staleDate: state.staleDate(now: Date()))
                await activity.update(content)
            }
        }.value
    }

    /// Call once an activity has ended so the dictionaries do not grow.
    public func clear(activityId: String) {
        chains.removeValue(forKey: activityId)
        states.removeValue(forKey: activityId)
    }
}

/// State transitions shared by the controller and the lock-screen intents.
public enum TimerActivityOps {
    /// Only an activity that can still be updated. ActivityKit keeps ended
    /// activities in `activities` for hours, so an id alone proves nothing.
    public static func running(_ id: String) -> Activity<TimerActivityAttributes>? {
        Activity<TimerActivityAttributes>.activities.first { $0.id == id && isLive($0.activityState) }
    }

    static func isLive(_ state: ActivityState) -> Bool {
        switch state {
        case .active, .stale: return true
        case .ended, .dismissed: return false
        @unknown default: return false
        }
    }

    /// Pushes `state` (with its staleDate) through the serializer and waits.
    public static func push(_ activity: Activity<TimerActivityAttributes>, _ state: TimerActivityAttributes.ContentState) async {
        let content = ActivityContent(state: state, staleDate: state.staleDate(now: Date()))
        // VERIFY: Activity is Sendable under StrictConcurrency; if not, capture activity.id and re-look it up inside.
        await ActivityUpdateSerializer.shared.enqueue(activityId: activity.id) {
            await ActivityUpdateSerializer.shared.store(state, for: activity.id)
            await activity.update(content)
        }.value
    }

    /// Freezes the widget on the current elapsed snapshot.
    public static func pause(activityId: String) async {
        guard let activity = running(activityId) else { return }
        await ActivityUpdateSerializer.shared.mutate(activityId: activityId, fallback: activity.content.state) { s in
            guard !s.isPaused else { return }
            s.pausedElapsed = s.elapsed(at: Date())
            s.isPaused = true
        }
    }

    /// Restarts ticking from the frozen snapshot.
    public static func resume(activityId: String) async {
        guard let activity = running(activityId) else { return }
        await ActivityUpdateSerializer.shared.mutate(activityId: activityId, fallback: activity.content.state) { s in
            guard s.isPaused else { return }
            s.virtualStartDate = Date().addingTimeInterval(-Double(s.pausedElapsed))
            s.isPaused = false
        }
    }

    /// Ends after any queued update has landed, so a final in-flight push can
    /// never arrive after the activity was dismissed.
    public static func end(activityId: String) async {
        guard let activity = running(activityId) else { return }
        await ActivityUpdateSerializer.shared.enqueue(activityId: activityId) {
            PendingTimerActionQueue.shared.discard(activityId: activityId)
            var final = await ActivityUpdateSerializer.shared.current(activityId, fallback: activity.content.state)
            final.pausedElapsed = final.elapsed(at: Date())
            final.isPaused = true
            await activity.end(ActivityContent(state: final, staleDate: nil), dismissalPolicy: .immediate)
        }.value
        await ActivityUpdateSerializer.shared.clear(activityId: activityId)
    }
}

/// App-side entry point. Holds at most one running session timer.
@MainActor
public final class TimerActivityController {
    public private(set) var activityId: String?

    /// Hex push tokens per activity, for an optional server push pipeline.
    public let pushTokenUpdates: AsyncStream<(activityId: String, token: String)>
    private let tokenContinuation: AsyncStream<(activityId: String, token: String)>.Continuation

    public init() {
        (pushTokenUpdates, tokenContinuation) = AsyncStream.makeStream()
        // Adopt an activity that outlived the previous process. ActivityKit
        // keeps it alive independent of the app.
        activityId = Activity<TimerActivityAttributes>.activities.first?.id
    }

    public var isSupported: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    /// Starts a Live Activity. `elapsed` seeds virtualStartDate directly (0 for
    /// a fresh session, nonzero when restoring one) so no second, racing update
    /// is needed to correct it. Ends any other running timer first.
    @discardableResult
    public func start(
        title: String,
        accentHex: String,
        targetSeconds: Int?,
        elapsed: Int = 0,
        isPaused: Bool = false,
        wrapUpBufferSeconds: Int = 15 * 60
    ) async -> String? {
        guard isSupported else { return nil }
        await endAll()
        let state = TimerActivityAttributes.ContentState(
            elapsed: elapsed, targetSeconds: targetSeconds, isPaused: isPaused, wrapUpBufferSeconds: wrapUpBufferSeconds
        )
        let content = ActivityContent(state: state, staleDate: state.staleDate(now: Date()))
        guard let activity = try? Activity.request(
            attributes: TimerActivityAttributes(title: title, accentHex: accentHex),
            content: content,
            pushType: .token
        ) else { return nil }
        activityId = activity.id
        observeTokens(activity)
        return activity.id
    }

    /// Pushes the app's authoritative elapsed time. Call on state changes and
    /// target edits, not on a timer; the visual tick is native.
    public func update(elapsed: Int, isPaused: Bool, targetSeconds: Int?, wrapUpBufferSeconds: Int = 15 * 60) async {
        guard let id = activityId else { return }
        guard let activity = TimerActivityOps.running(id) else {
            // Swiped away, dismissed, or ended by the system. Drop the id so a
            // caller can request a fresh activity instead of updating nothing.
            activityId = nil
            return
        }
        let state = TimerActivityAttributes.ContentState(
            elapsed: elapsed, targetSeconds: targetSeconds, isPaused: isPaused, wrapUpBufferSeconds: wrapUpBufferSeconds
        )
        await TimerActivityOps.push(activity, state)
    }

    public func pause() async {
        if let id = activityId { await TimerActivityOps.pause(activityId: id) }
    }

    public func resume() async {
        if let id = activityId { await TimerActivityOps.resume(activityId: id) }
    }

    public func end() async {
        guard let id = activityId else { return }
        activityId = nil
        await TimerActivityOps.end(activityId: id)
    }

    /// Ends every running timer activity, including orphans from a killed process.
    public func endAll() async {
        activityId = nil
        for activity in Activity<TimerActivityAttributes>.activities {
            await TimerActivityOps.end(activityId: activity.id)
        }
    }

    /// Call at launch, passing the activity id saved beside your session.
    /// Ends activities that do not belong to the restored session, and drops an
    /// id the system already ended, so a crashed rep cannot leave a timer
    /// ticking on the lock screen until someone starts a new one.
    public func reconcile(keeping savedActivityId: String?) async {
        for activity in Activity<TimerActivityAttributes>.activities where activity.id != savedActivityId {
            await TimerActivityOps.end(activityId: activity.id)
        }
        if let savedActivityId, TimerActivityOps.running(savedActivityId) != nil {
            activityId = savedActivityId
        } else {
            activityId = nil
        }
    }

    /// Call on launch and on every foreground. Returns lock-screen taps for the
    /// current activity, oldest first, so the app can replay them against its
    /// own session model (each carries its tap time). The Live Activity itself
    /// was already updated by the intent. Clears the queue.
    /// Pass the activity id the app saved with its session when relaunching:
    /// after a lock-screen End the activity is gone, so `activityId` is nil.
    public func drainPendingActions(for id: String? = nil) -> [PendingTimerAction] {
        let actions = PendingTimerActionQueue.shared.drain(activityId: id ?? activityId)
        if actions.last?.kind == .end || (activityId.map { TimerActivityOps.running($0) == nil } ?? false) {
            activityId = nil
        }
        return actions
    }

    private func observeTokens(_ activity: Activity<TimerActivityAttributes>) {
        let id = activity.id
        let continuation = tokenContinuation
        // Unmanaged on purpose: the sequence finishes when the activity ends.
        Task {
            for await data in activity.pushTokenUpdates {
                continuation.yield((id, data.map { String(format: "%02x", $0) }.joined()))
            }
        }
    }
}
