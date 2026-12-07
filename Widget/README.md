# Widget extension

Source for the Live Activity widget. It uses `Packages/TimerActivityKit`.

## Add it in Xcode

1. File > New > Target > Widget Extension. Name it `TimerWidget`. Turn off "Include Configuration App Intent". Turn on "Include Live Activity" only if you want Xcode's sample, then delete the generated Swift files.
2. Add the files in this folder to the new target: `TimerWidgetBundle.swift`, `TimerLiveActivityWidget.swift`, `TimerIntents.swift`. Set the target's Info.plist to `Widget/Info.plist` (Build Settings > Info.plist File).
3. Add `TimerIntents.swift` to the app target too (File inspector > Target Membership). The intents must be in the app so `perform()` runs in the app process.
4. Link `TimerActivityKit` to both targets: General > Frameworks and Libraries > + > TimerActivityKit. Add the local package first if the project does not have it.
5. Set the widget target's deployment target to iOS 17.0.

## App Group

1. In Signing & Capabilities, add App Groups to the app target and the widget target. Use the same group, for example `group.com.example.myapp`.
2. Add a `TimerAppGroup` key with that group id to both Info.plist files. `Widget/Info.plist` builds it from an `APP_BUNDLE_ID` build setting; define that setting or replace the value with the literal group id.

The pending tap queue lives in that group.

## App Info.plist

Add:

```xml
<key>NSSupportsLiveActivities</key>
<true/>
<key>TimerAppGroup</key>
<string>group.com.example.myapp</string>
```

## Tint

The widget has no theme dependency. The accent comes from `TimerActivityAttributes.accentHex`, which the app passes to `start`.
