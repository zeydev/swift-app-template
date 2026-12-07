# NotifyKit

Thin helper over `UNUserNotificationCenter`: weekly reminders, permission handling, and cancellation that confirms by re-reading.

```swift
let os = await Notify.requestPermission()          // .notDetermined / .denied / .authorized
if os == .authorized && remindersOn {              // remindersOn is the app's stored in-app choice
    try await Notify.scheduleWeekly(id: "weekly-review", title: "Weekly review",
                                    body: "See your week.", weekday: .monday, hour: 19, minute: 0)
}
let gone = await Notify.cancel(ids: ["weekly-review"])   // false if still pending after re-checks
```

Rules:

- OS permission and the in-app choice are two separate values. Turning reminders off in the app does not revoke OS permission, and a denied OS prompt does not flip the in-app choice. Schedule only when both allow it.
- `cancel` confirms by re-reading `pendingNotificationRequests`. If it returns false, keep the "cancel pending" state and retry later.
- `DateComponents.weekday`: Sunday = 1, Monday = 2, so Monday is 2, not 1. Use the `Weekday` enum.
- Scheduling with an existing identifier replaces that request.
- Serialize whole-set reconciliation in the app (one task at a time, re-read the current owner before scheduling) so a stale callback cannot schedule reminders for a previous account. This package does not do that.

No unit tests: every call goes to the system center.
