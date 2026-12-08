# SharedStore

The bridge between the app and its home screen widget.

The app builds a `WidgetSnapshot`, `SharedStore` writes it as JSON into the App Group container, and `WidgetBridge` asks WidgetKit to reload. The widget extension reads the same file. Nothing else crosses the process boundary.

```swift
let snapshot = WidgetSnapshot(
    title: "Library",
    subtitle: "3 items",
    symbol: "books.vertical",
    accentHex: "A33028",
    url: URL(string: "myapp://library"),
    rows: [.init(id: "a", title: "First")],
    updatedAt: .now
)

try WidgetBridge.publish(snapshot, appGroup: Bundle.main.appGroupID)
```

## Rules

- The App Group id lives in the `AppGroupID` Info.plist key of both the app and the widget. Both bundles are separate processes, so neither reads the other's plist. `App/App.entitlements` and `Widget/WidgetExtension.entitlements` must declare the same group.
- A file, not `UserDefaults(suiteName:)`. A widget reload can run before UserDefaults finishes its cross-process sync; an atomic file write is visible as soon as the rename lands.
- `read()` returns nil for a missing, corrupt or newer-schema file. A widget renders its placeholder instead of crashing.
- `WidgetBridge.publish` throws `SharedStoreError.missingAppGroup` when the group is not configured. That is a setup error, so debug builds surface it immediately.
- `TimelinePlan` decides when the widget re-reads on its own. The app reload is the primary path; the plan only covers the gap while the app is not running.
- `staleAfter` is optional. Set it when the widget shows time-sensitive data; otherwise the default 30 minute interval applies.

## Tests

`SharedStoreTests` covers the round trip, newest-write-wins, a corrupt file, `clear`, a missing group, and every `TimelinePlan` branch. Everything runs on the iOS simulator without a device or an App Group entitlement.
