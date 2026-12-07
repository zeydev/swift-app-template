# Live Activity sample

The template used to ship a running-session timer as a Live Activity: lock screen, Dynamic Island, and Pause / Resume / End buttons. It was removed because it only makes sense for an app with a running clock, and every other app paid for it in build time, entitlements and review surface.

The code is still in history. Restore it with:

```sh
git checkout sample/live-activity -- Packages/TimerActivityKit Widget
```

Then add back what `project.yml` lost: the `TimerActivityKit` package, the `TimerWidget` app-extension target, `Widget/TimerIntents.swift` as a member of the App target, `NSSupportsLiveActivities`, the `TimerAppGroup` Info.plist key, and the App Group in `App/App.entitlements` and `Widget/TimerWidget.entitlements`. Run `xcodegen` after. `git show sample/live-activity:project.yml` has the exact block.

The app side went too: `FocusSession` and the Focus tab in `App/TemplateApp.swift`. Read them with `git show sample/live-activity:App/TemplateApp.swift` and wire them back into your own screen rather than restoring the whole file.

## Decisions that matter more than the code

- **One activity per session.** Starting a second one ends the first. Two activities for one session confuse the lock screen and make the tap queue ambiguous.
- **The widget owns the clock.** `ContentState` stores `virtualStartDate = now - elapsed`, and the widget renders `Text(timerInterval:)`. The count keeps ticking with no pushes, so the app does not need a timer in the background.
- **`staleDate` has two boundaries.** One at the target, so the system re-renders when a countdown flips to overtime. One at target plus a wrap-up buffer, for a hint that the session is running long. A nil target counts up with no flips.
- **Pause freezes, resume re-seeds.** Pause stores `pausedElapsed`; resume sets `virtualStartDate` from it. Never accumulate deltas, which drift.
- **Pause, resume and update run on one serial chain.** Read-modify-write happens inside the update, so a pause followed by a resume cannot read stale state.
- **Liveness is checked, not assumed.** A stored activity id can outlive its activity. Read `activityState` before updating, drop a dead id, and reconcile at launch by ending anything the app does not own.
- **Lock-screen taps are queued as well as applied.** Apply the tap immediately when the app is running, and append it to an ordered, capped queue in the App Group. On foreground, drain the queue in order so Pause then Resume while the app was dead yields both. Scope the drain to the current activity id so a stale queue cannot act on a new session.
- **The App Group is asserted.** Without the suite, taps silently fail to cross processes. Fail loudly in debug instead.

## What still needs a device

Whether a lock-screen button runs in the app process or the widget's, whether a queued tap arrives after a cold launch, whether the Dynamic Island compact timer truncates on long sessions, and whether the second `staleDate` boundary re-renders after backgrounding. None of that can be settled by a compiler.
