# App

A minimal app target that wires the template packages together: a launch intro, a Focus tab that starts and ends a Live Activity, a Library tab that writes to the local store and schedules a sync, and a Profile tab that signs in, signs out and deletes the account.

## Create the Xcode project

The project is generated, not committed. `project.yml` is the source of truth.

1. `brew install xcodegen`
2. `cp App/Config.example.xcconfig App/Config.xcconfig` and fill in the values. `Config.xcconfig` is git-ignored.
3. Run `xcodegen` from the repo root. It writes `AppTemplate.xcodeproj`, which is also git-ignored, so rerun it after editing `project.yml` or adding files.
4. Open the project and set your team under Signing & Capabilities for both the App and TimerWidget targets.
5. Enable the App Group `group.com.example.apptemplate` on the App ID and on the widget's App ID in the developer portal, or change the id in all four places listed in `Widget/README.md`.
6. Add the Sign in with Apple capability to the app target.
7. Build and run.

## Info.plist

XcodeGen generates `App/Info.generated.plist` from `project.yml` and fills the config keys from `Config.xcconfig` at build time. Do not edit the generated file. Add new keys under `targets.App.info.properties` in `project.yml`.

`AppConfig.load` refuses to start when a required key is missing or still holds the example value, so a half-configured build fails with a clear message instead of a network error.

Release builds also stop at launch if `REVENUECAT_API_KEY` starts with `test_`.

## What the demo exercises

| Tab | Covers |
|---|---|
| Focus | `TimerActivityKit`, the widget, the lock-screen Pause/Resume/End queue, and the tap replay on foreground |
| Library | `LocalStore` save, delete and fetch, plus `SyncEngine.scheduleSync` |
| Settings | `AccountKit` sign in, password recovery, sign out and deletion; `NotifyKit` permission and scheduling; `UXKit` export, feedback and rating; the analytics consent toggle |

Analytics starts off. Settings has the toggle, and the choice is replayed into `Telemetry.setConsent` on every launch.
