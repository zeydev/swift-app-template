import ActivityKit
import AppIntents
import TimerActivityKit

// Add this file to BOTH the app target and the widget target.
// The widget needs the types so Button(intent:) type-checks. iOS runs
// LiveActivityIntent.perform() in the app's process when the app contains the
// intent, so the real work happens there.
// VERIFY: confirm on device that perform() runs in the app process (Apple's
// docs do not state it outright). If it runs in the widget process, the App
// Group queue still carries the tap; only the direct activity update may no-op.

struct PauseTimerIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Pause"

    @Parameter(title: "Activity ID")
    var activityId: String

    init() {}
    init(activityId: String) { self.activityId = activityId }

    func perform() async throws -> some IntentResult {
        await TimerActivityOps.pause(activityId: activityId)
        PendingTimerActionQueue.shared.record(.init(kind: .pause, activityId: activityId))
        return .result()
    }
}

struct ResumeTimerIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Resume"

    @Parameter(title: "Activity ID")
    var activityId: String

    init() {}
    init(activityId: String) { self.activityId = activityId }

    func perform() async throws -> some IntentResult {
        await TimerActivityOps.resume(activityId: activityId)
        PendingTimerActionQueue.shared.record(.init(kind: .resume, activityId: activityId))
        return .result()
    }
}

struct EndTimerIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "End"

    @Parameter(title: "Activity ID")
    var activityId: String

    init() {}
    init(activityId: String) { self.activityId = activityId }

    func perform() async throws -> some IntentResult {
        // Record after ending: end() discards queued taps for this activity,
        // and the app must still learn that the session stopped and when.
        let tap = PendingTimerAction(kind: .end, activityId: activityId)
        await TimerActivityOps.end(activityId: activityId)
        PendingTimerActionQueue.shared.record(tap)
        return .result()
    }
}
