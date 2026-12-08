# Widget pattern

A home screen widget built from four parts: a shared container, a small snapshot type, a timeline provider, and an app-side publish call. The template ships all four, and every app changes only the snapshot fields and the layout.

## The four parts

1. **App Group.** The app and the extension are separate processes with separate containers. `com.apple.security.application-groups` in both entitlements gives them one folder. The id appears in three places: `App/App.entitlements`, `Widget/WidgetExtension.entitlements`, and the `AppGroupID` Info.plist key in both bundles. A mismatch is silent: the widget just shows its empty state.
2. **`SharedStore`.** Reads and writes one JSON file in that folder. The app writes, the widget reads. It is a file rather than `UserDefaults` because a reload can start before the defaults suite finishes syncing across processes.
3. **Timeline provider.** Reads the file, returns one entry, and asks for the next refresh. The widget has no network and no background execution of its own.
4. **`WidgetBridge`.** Writes the snapshot and calls `WidgetCenter.shared.reloadAllTimelines()`.

## What belongs in a snapshot

Send display strings and numbers, not the model layer. A widget gets a few hundred milliseconds and a small memory budget, and the extension does not link your app's packages.

The template's `WidgetSnapshot` has a title, an optional subtitle, a symbol, an accent hex, an optional deep link, up to three rows, and two dates. Reshape it per app. Keep it `Codable`, keep it small, and keep a `placeholder` for the gallery.

## Refresh rules

- **The app reloads after every write.** That is the primary path and the only way the widget reflects a change immediately.
- **The widget re-reads on its own schedule.** `TimelinePlan` returns `staleAfter` when it is in the future, otherwise 30 minutes. With no snapshot it retries in 15 minutes so a missed reload heals.
- **Do not reload on a timer.** `reloadAllTimelines` is rate limited, and a reload loop drains the user's battery for nothing. Publish when the data actually changes.
- **Set `staleAfter` for time-sensitive data.** A countdown or a "today" summary is wrong after the boundary, so point `staleAfter` at it.

## Configuration intent

A static widget shows one thing. An `AppIntentConfiguration` lets the user pick what it shows without an app update. The template's `StatusWidgetIntent` offers Compact and Detailed.

- Use `AppIntentConfiguration(kind:intent:provider:content:)` and `AppIntentTimelineProvider`. The provider methods are `placeholder(in:)`, `snapshot(for:in:)` and `timeline(for:in:)`, all async except the placeholder.
- `placeholder(in:)` gets no configuration, so it must return a default layout. Never read disk there.
- Keep the `kind` string stable. Changing it orphans widgets already on a home screen.
- The intent lives in the widget target, not in a package, unless the app also needs the same enum.
- A `WidgetConfigurationIntent` adds a gear to the widget, so the default must look right before the user touches it.

## Layout rules

- `.supportedFamilies` decides which sizes exist. The template ships small, medium and lock screen rectangular.
- `.containerBackground(for: .widget)` is required on iOS 17. A widget without it fails to render.
- Lock screen families should stay nearly transparent. The system applies its own vibrant rendering.
- Keep text short and let the system truncate. A widget cannot scroll.
- `.widgetURL` on the root view opens a deep link. Handle it in `onOpenURL` before forwarding anything to auth.
- Give each family its own layout instead of one shrinking view. A medium widget with a list and a small one with one number are different designs.

## Pitfalls

- A widget `kind` is part of the user's home screen. Renaming it orphans every placed instance.
- The extension cannot read the app's `LocalStore`, call your API, or see `@State`. Everything it draws comes from the snapshot.
- The gallery runs `placeholder(in:)`, so it must never read disk or depend on data.
- `snapshot(for:in:)` may run with no file. Return the placeholder rather than an empty view.
- A decode failure must render, not throw. `SharedStore.read()` returns nil on any problem.
- Widgets do not run in the simulator's normal app process. Testing the gallery needs a simulator or device with the extension installed.
- Widgets appear in the privacy report. If the snapshot contains personal data, declare it in the app's manifest and the privacy label.

## Testing without a device

`SharedStore` is Foundation-only and takes an injectable directory, so unit tests cover the round trip, corrupt files, and every refresh branch on the simulator. The widget's layout and the App Group crossing processes are device checks.

## Adding a second widget

Add a file, add the type to `TemplateWidgetBundle`, and give it its own `kind` and snapshot shape. Two widgets can share one snapshot file if they render different parts of it, or use separate keys by passing a different file name.
