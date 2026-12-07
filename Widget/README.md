# Widget extension

Source for the Live Activity widget. It uses `Packages/TimerActivityKit`.

## Add it in Xcode

Already wired by `project.yml`: the `TimerWidget` target builds `Widget/TimerWidgetBundle.swift`, `Widget/TimerLiveActivityWidget.swift` and `Widget/TimerIntents.swift`, sets `Widget/Info.plist`, and links `TimerActivityKit`. `TimerIntents.swift` is also a member of the App target so the intents resolve to the app's copy. Run `xcodegen` after any change here.

If you are copying these files into an existing project by hand instead:

1. File > New > Target > Widget Extension. Name it `TimerWidget`. Turn off "Include Configuration App Intent", and turn off "Include Live Activity" so Xcode does not add its sample files.
2. Add the three Swift files to the new target, and set Build Settings > Info.plist File to `Widget/Info.plist`.
3. Add `TimerIntents.swift` to the app target too. The intents must be in the app so `perform()` runs in the app process.
4. Link `TimerActivityKit` to both targets.
5. Set the widget target's deployment target to iOS 17.0.
6. Grant the App Group to both targets (next section).

## App Group

`App/App.entitlements` and `Widget/TimerWidget.entitlements` already declare the group, and `project.yml` points each target at its file. The value is `group.com.example.apptemplate`.

To rename it, change all four places together:

1. `App/App.entitlements`
2. `Widget/TimerWidget.entitlements`
3. `TimerAppGroup` in `project.yml` under `targets.App.info.properties`
4. `TimerAppGroup` in `Widget/Info.plist`

Then enable that group on both App IDs in the developer portal. Without the entitlement on both targets, `UserDefaults(suiteName:)` falls back to `.standard`, which is per process, and a lock-screen tap never reaches the app. The simulator does not enforce the entitlement, so this only fails on a device.

Check `PendingTimerActionQueue.shared.isShared` at launch if you want to assert it.

The pending tap queue lives in that group.

## App Info.plist

XcodeGen writes these from `project.yml`:

```xml
<key>NSSupportsLiveActivities</key>
<true/>
<key>TimerAppGroup</key>
<string>group.com.example.apptemplate</string>
```

## Tint

The widget has no theme dependency. The accent comes from `TimerActivityAttributes.accentHex`, which the app passes to `start`.
