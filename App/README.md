# App

A minimal app target that wires the template packages together: a launch intro, a Library tab that writes to the local store, schedules a sync and publishes the widget snapshot, and a Settings tab that signs in, manages reminders and privacy, and deletes the account.

## Create the Xcode project

The project is generated, not committed. `project.yml` is the source of truth.

1. `brew install xcodegen`
2. `cp App/Config.example.xcconfig App/Config.xcconfig` and fill in the values. `Config.xcconfig` is git-ignored.
3. Run `xcodegen` from the repo root. It writes `AppTemplate.xcodeproj`, which is also git-ignored, so rerun it after editing `project.yml` or adding files.
4. Open the project and set your team under Signing & Capabilities for the App and WidgetExtension targets.
5. Add the Sign in with Apple capability to the app target.
6. Enable the App Group `group.com.example.apptemplate` on both App IDs in the developer portal.
7. Build and run.

`App/App.entitlements` and `Widget/WidgetExtension.entitlements` declare the shared group. Keep them identical, and keep the `AppGroupID` key in `project.yml` in step with both. A mismatch leaves the widget on its empty state.

## Info.plist

XcodeGen generates `App/Info.generated.plist` from `project.yml` and fills the config keys from `Config.xcconfig` at build time. Do not edit the generated file. Add new keys under `targets.App.info.properties` in `project.yml`.

`AppConfig.load` refuses to start when a required key is missing or still holds the example value, so a half-configured build fails with a clear message instead of a network error.

Release builds also stop at launch if `REVENUECAT_API_KEY` starts with `test_`.

## What the demo exercises

| Tab | Covers |
|---|---|
| Library | `LocalStore` save, delete and fetch, `SyncEngine.scheduleSync`, and the `SharedStore` widget snapshot |
| Settings | `AccountKit` sign in, password recovery, sign out and deletion; `NotifyKit` permission and scheduling; `UXKit` export, feedback and rating; the analytics consent toggle |

Analytics starts off. Settings has the toggle, and the choice is replayed into `Telemetry.setConsent` on every launch.

The demo has no Home screen of its own. Add one as the first entry in the `tabs` array in `TemplateApp.swift` and shift the case indices.

## The widget

`Widget/` is a separate target with its own process. The app calls `publishWidget` after launch, after an edit and on foreground, and `WidgetBridge` writes the snapshot and reloads timelines. The widget can read only that file, so every change it should show needs a publish. Change the fields in `publishWidget` in `TemplateApp.swift` and the layouts in `Widget/StatusWidget.swift`.
