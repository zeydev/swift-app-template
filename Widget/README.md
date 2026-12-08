# Widget extension

A home screen widget that shows the last snapshot the app published. Small, medium and lock screen rectangular families.

Files:

- `TemplateWidgetBundle.swift` is the extension entry point. Add a widget by adding it to the bundle.
- `StatusWidget.swift` has the timeline provider, the entries and the three family layouts.
- `WidgetExtension.entitlements` declares the App Group.
- `PrivacyInfo.xcprivacy` is the widget's manifest. It reads a file and collects nothing, so it declares nothing.

`project.yml` wires the `WidgetExtension` target, generates `Widget/Info.generated.plist`, embeds the extension in the app, and links `SharedStore`. Run `xcodegen` after changing this folder.

## How data arrives

The app calls `WidgetBridge.publish(...)`, which writes `widget-snapshot.json` into the App Group and reloads timelines. The provider reads that file and picks a refresh date with `TimelinePlan`. A widget cannot fetch on its own, so the app is responsible for every update.

## Setup

1. Enable the App Group `group.com.example.apptemplate` on the app's App ID and the widget's App ID in the developer portal. `tools/rename.py` rewrites the id when you rename the template.
2. Keep the group identical in three places: `App/App.entitlements`, `Widget/WidgetExtension.entitlements`, and the `AppGroupID` value in `project.yml` (which lands in both Info.plist files).
3. Set your team for both targets, then run the app once so the widget has a snapshot.

## Changing it

- Replace the content of `WidgetSnapshot` in the `SharedStore` package with the fields the widget should draw.
- Change the layouts in `StatusWidget.swift` and the families in `supportedFamilies`.
- Keep the widget `kind` stable. Renaming it orphans widgets users already placed.
- If you switch `SharedStore` to `UserDefaults(suiteName:)`, add the app group UserDefaults reason `1C8F.1` to the widget's privacy manifest.

## Device only

The gallery, the accent and vibrant rendering modes, and whether `.containerBackground` looks right in dark mode need a device or a simulator with the widget installed. The build in CI only proves it compiles.
