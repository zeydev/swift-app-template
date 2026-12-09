# App

A minimal app target that wires the template packages together: a first-run onboarding with a consent gate, a launch intro, a Library tab that writes to the local store, schedules a sync and publishes the widget snapshot, a paywall, What's New, a debug-only developer menu, and a Settings tab that signs in, manages permissions and privacy, and deletes the account.

## Create the Xcode project

The project is generated, not committed. `project.yml` is the source of truth.

1. `brew install xcodegen`
2. `cp App/Config.example.xcconfig App/Config.xcconfig` and fill in the values. `Config.xcconfig` is git-ignored.
3. Run `xcodegen` from the repo root. It writes `AppTemplate.xcodeproj`, which is also git-ignored, so rerun it after editing `project.yml` or adding files.
4. Open the project and set your team under Signing & Capabilities for the App and WidgetExtension targets.
5. Add the Sign in with Apple capability, and Push Notifications if you use `PushRegistrar`, to the app target.
6. Enable the App Group `group.com.example.apptemplate` on both App IDs in the developer portal.
7. Select `Store.storekit` in the App scheme if you want local purchases. XcodeGen regenerates the scheme, so reselect it after every `xcodegen`.
8. Build and run.

`App/App.entitlements` and `Widget/WidgetExtension.entitlements` declare the shared group. Keep them identical, and keep the `AppGroupID` key in `project.yml` in step with both. A mismatch leaves the widget on its empty state.

## Info.plist

XcodeGen generates `App/Info.generated.plist` from `project.yml` and fills the config keys from `Config.xcconfig` at build time. Do not edit the generated file. Add new keys under `targets.App.info.properties` in `project.yml`.

`AppConfig.load` refuses to start when a required key is missing or still holds the example value, so a half-configured build fails with a clear message instead of a network error.

Release builds also stop at launch if `REVENUECAT_API_KEY` starts with `test_`.

The generated plist already carries the camera, photo library and Face ID usage strings, plus `PRIVACY_POLICY_URL`, `TERMS_OF_SERVICE_URL` and `APP_STORE_URL`. An empty policy URL hides the link in onboarding and on the paywall; a non-https value fails the launch with a readable error.

## What the demo exercises

| Surface | Covers |
|---|---|
| Onboarding | Three pages, policy links, a versioned legal gate, and a separate analytics choice that defaults to off |
| Library | `LocalStore` save, delete and fetch, `SyncEngine.scheduleSync`, and the `SharedStore` widget snapshot |
| Paywall | `BillingService` offerings turned into `PaywallPlan` rows, trial eligibility, purchase, restore, pending and premium states |
| Settings | `AccountKit` sign in, password recovery, sign out and deletion; `NotifyKit` permission, scheduling and APNs registration; `UXKit` permission primers, biometric lock, export, feedback and rating; the analytics consent toggle |
| What's New | Shows once per version, never on a first launch |
| Developer | Debug only: replay onboarding, clear the widget snapshot, open the paywall, inspect config and network state |

Analytics starts off. Onboarding and Settings both write the same choice, and it is replayed into `Telemetry.setConsent` on every launch. `CrashReporter.start()` runs after `Telemetry.configure`, so a MetricKit diagnostic is gated by the same consent.

The demo has no Home screen of its own. Add one as the first entry in the `tabs` array in `TemplateApp.swift` and shift the case indices.

## First run and the URL router

`TemplateApp.init` decides between onboarding and What's New. ShellKit's `Router` owns the widget and paywall deep links; `onOpenURL` hands anything it does not recognise to `AccountService`, so auth callbacks keep working.

Bump ShellKit's `ConsentGate.version` when the terms change. That shows the gate to every user again instead of carrying an old acceptance forward.

ShellKit's `WhatsNewGate.shouldShow(current:)` compares the seen version with `CFBundleShortVersionString`, so the sheet appears on the first launch of a new version and never for a brand-new install.

## The widget

`Widget/` is a separate target with its own process. The app calls `publishWidget` after launch, after an edit and on foreground, and `WidgetBridge` writes the snapshot and reloads timelines. The widget can read only that file, so every change it should show needs a publish. Change the fields in `publishWidget` in `TemplateApp.swift` and the layouts in `Widget/StatusWidget.swift`.
