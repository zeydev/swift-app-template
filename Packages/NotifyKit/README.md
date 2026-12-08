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

## Remote push registration

`PushRegistrar` gets an APNs device token after the OS permission is granted. It does not talk to APNs itself and does not need a third-party SDK.

```swift
@main
struct TemplateApp: App {
    @UIApplicationDelegateAdaptor(PushAppDelegate.self) private var pushDelegate
    ...
}

let permission = await PushRegistrar.shared.register()   // .authorized / .provisional / .denied
if let token = PushRegistrar.shared.token {              // lowercase hex, nil until APNs answers
    await api.savePushToken(token)
}
if let problem = PushRegistrar.shared.lastError {        // short message, safe to show or log
    print(problem)
}
```

Setup the app must do:

1. Add the Push Notifications capability to the app target in Xcode. It writes `aps-environment` into `App/App.entitlements` (XcodeGen users add it to the file directly, with value `development`; a distribution profile signs it as `production`). Without the entitlement, `registerForRemoteNotifications()` fails with `NSCocoaErrorDomain 3010`.
2. Add the `@UIApplicationDelegateAdaptor(PushAppDelegate.self)` property to the `App` struct, or merge its two methods into the app's existing `UIApplicationDelegate`. SwiftUI installs one delegate only, so a second adaptor replaces the first.
3. Keep `Notify.installDelegate()` at launch. The notification center delegate and the app delegate are separate objects and one does not cover the other.

Rules:

- `register()` asks for permission first and only then calls `UIApplication.shared.registerForRemoteNotifications()`. Once the OS answer is denied it is final, so retrying opens no prompt; send the user to Settings.
- The token is only delivered through the app delegate callbacks, which land on the main thread. `token` and `lastError` are main-actor state for that reason.
- Upload the token on every launch, not once. iOS can issue a new token after a restore, a reinstall or an OS update.
- Never log, print or store the token in analytics. Treat it as a credential for push delivery and remove it from the backend on sign-out.
- A simulator does not produce a real APNs device token, so `token` stays nil there. Test registration on a device. Simulated pushes (`xcrun simctl push`) exercise your handling code, not registration.
