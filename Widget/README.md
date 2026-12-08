# Widget extension

A home screen widget that shows the last snapshot the app published. Small, medium and lock screen rectangular families.

Files:

- `TemplateWidgetBundle.swift` is the extension entry point. Add a widget by adding it to the bundle.
- `StatusWidget.swift` has the timeline provider, the entries and the three family layouts.
- `StatusWidgetIntent.swift` has the App Intents configuration: `StatusWidgetIntent` and its `WidgetLayout` parameter.
- `WidgetExtension.entitlements` declares the App Group.
- `PrivacyInfo.xcprivacy` is the widget's manifest. It reads a file and collects nothing, so it declares nothing.

`project.yml` wires the `WidgetExtension` target, generates `Widget/Info.generated.plist`, embeds the extension in the app, and links `SharedStore`. Run `xcodegen` after changing this folder.

## How data arrives

The app calls `WidgetBridge.publish(...)`, which writes `widget-snapshot.json` into the App Group and reloads timelines. The provider reads that file and picks a refresh date with `TimelinePlan`. A widget cannot fetch on its own, so the app is responsible for every update.

## Configuration

The widget uses `AppIntentConfiguration`, so users can edit it from the widget gallery or by long-pressing a placed widget and choosing Edit Widget.

- `StatusWidgetIntent` is the `WidgetConfigurationIntent`. It has one `@Parameter` named `Layout`, which is a `WidgetLayout` app enum.
- `WidgetLayout.compact` draws the title, subtitle and time only, with no rows.
- `WidgetLayout.detailed` is the default. It keeps the existing layout: up to three rows in the medium family and the first row in the accessory family.
- The small family has no rows in either layout, because it never had any.
- The choice is stored per placed widget, so two Status widgets on one screen can use different layouts.
- The provider reads `configuration.layout` into `StatusEntry.layout`, and the view reads it from there. The data path is unchanged: the snapshot still comes from the App Group file.

To add a setting, add a second `@Parameter` to `StatusWidgetIntent`, then read `configuration` in `StatusProvider.snapshot(for:in:)` and `StatusProvider.timeline(for:in:)`. `placeholder(in:)` receives no configuration, so it always draws the defaults.

## Setup

1. Enable the App Group `group.com.example.apptemplate` on the app's App ID and the widget's App ID in the developer portal. `tools/rename.py` rewrites the id when you rename the template.
2. Keep the group identical in three places: `App/App.entitlements`, `Widget/WidgetExtension.entitlements`, and the `AppGroupID` value in `project.yml` (which lands in both Info.plist files).
3. Set your team for both targets, then run the app once so the widget has a snapshot.

## Changing it

- Replace the content of `WidgetSnapshot` in the `SharedStore` package with the fields the widget should draw.
- Change the layouts in `StatusWidget.swift` and the families in `supportedFamilies`.
- Add or rename layout options in `WidgetLayout` in `StatusWidgetIntent.swift`. Update `StatusWidgetView.visibleRows` too, because it only treats `.detailed` as showing rows.
- Keep the widget `kind` stable. Renaming it orphans widgets users already placed.
- If you switch `SharedStore` to `UserDefaults(suiteName:)`, add the app group UserDefaults reason `1C8F.1` to the widget's privacy manifest.

## Device only

The gallery, the accent and vibrant rendering modes, and whether `.containerBackground` looks right in dark mode need a device or a simulator with the widget installed. The build in CI only proves it compiles.

The configuration intent needs the same treatment. The widget gallery, the edit sheet, the default layout it shows, and the parameter summary all render only on a device or simulator. Xcode previews and a CI build do not prove the intent is picked up or that the editor shows the Layout parameter.
