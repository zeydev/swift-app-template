# TimerActivityKit

A running session timer as a Live Activity on the lock screen and in the Dynamic Island. iOS 17+. The app and the widget extension both link this package, so `TimerActivityAttributes` has one definition.

## How it ticks

`ContentState.virtualStartDate` is `now - elapsed`. The widget renders `Text(timerInterval:)` from it, so the clock ticks with no pushes. The `staleDate` on each update makes the system re-render at the target (countdown flips to `+overtime`) and again at target plus `wrapUpBufferSeconds` (shows a wrap-up hint). A nil `targetSeconds` counts up with no flips.

## Use from the app

```swift
let timer = TimerActivityController()
let id = await timer.start(title: "Deep work", accentHex: "#A33028", targetSeconds: 25 * 60)
// save `id` with your session model
await timer.pause()
await timer.resume()
await timer.update(elapsed: 600, isPaused: false, targetSeconds: 30 * 60) // target edited
await timer.end()

// On launch and on every foreground (scenePhase == .active):
for tap in timer.drainPendingActions(for: savedId) {
    // apply tap.kind (.pause / .resume / .end) to your session at tap.at
}
```

Lock-screen taps update the Live Activity right away and also go into an ordered queue (capped at 8) in the App Group. The app replays them in order with `drainPendingActions`, so Pause then Resume while the app was dead yields both. Taps for any other activity are dropped.

All content pushes for one activity go through `ActivityUpdateSerializer`, so they land in call order.

## Remote updates (optional)

`start` requests the activity with `pushType: .token`. `timer.pushTokenUpdates` yields `(activityId, hexToken)`. To flip the display with a real APNs push while the app is suspended, send the token to your server and have it post `liveactivity` pushes with a `content-state` that matches `ContentState`'s JSON keys. This template does not ship that server. Without it, the `staleDate` re-render covers the flips on a best-effort basis.

## Setup

See `Widget/README.md`.
