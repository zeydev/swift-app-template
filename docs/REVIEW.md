# Review pass

Six code reviews went over the template: the app and widget, AccountKit, BillingKit plus TelemetryKit plus NotifyKit, DataKit, UXKit plus DesignKit, and the Supabase backend. A seventh pass compared it against published SwiftUI templates.

CI proves the code compiles and the unit tests pass. It does not prove behaviour on a device. Items under "Open findings" are not fixed.

The Live Activity sample that used to live in `Packages/TimerActivityKit` and `Widget/` was removed as app-specific. It is tagged `sample/live-activity`; `docs/patterns/live-activity.md` says what it taught and how to restore it.

## Fixed

### Account and session
- Session restore no longer looks like a sign-out. `AccountService` seeds `userId` from the stored session and exposes `isRestoringSession`; the app ignores the first nil.
- Sign-up while signed in clears `userId` when no session comes back.
- Account deletion clears the local session even if `/logout` fails, so a deleted user cannot stay signed in and keep syncing.
- Deletion replay parses `not_deleted` at status 200, which is how the function answers a retry.
- Deep links carry their OTP type. `AuthLinkType` reads `type` from the query or fragment, maps signup, invite, magiclink, recovery, email_change and the generic `email`, and an unknown type falls back to `.email` so GoTrue can search both token columns.
- `cancelPasswordRecovery()` exists, and Settings has a new-password screen and shows `linkError`.
- The Apple display name writes to `profiles` with `update`, matching the grants.
- `submitFeedback(_:)` lives in AccountKit so the app never names a Supabase table.
- The sign-in fence bumps its generation inside the fenced operation, so a queued sign-out can no longer delete the session that just succeeded.
- The Apple bridge cancels its controller on completion, cancels the previous sheet, and resumes on task cancellation, so one stalled Apple request cannot block every later sign-in.

### Local store and sync
- Every pushed row carries `user_id`, so the server's cross-account check is live. A push that races an account switch fails with 42501 instead of writing into the new account.
- `write()` reads the owner inside the transaction and `setOwner()` publishes it under the same lock, so a save cannot land under the previous owner.
- `observe()` returns `AsyncStream<[T]>` and finishes when the owner changes.
- Ties go to the server on both sides, so two devices converge. `Int64.max` clamps instead of trapping.
- Quarantine is reversible: a newer app version retries flagged rows and clears the flag when they decode.
- Five store tests cover adoption, owner isolation, `markPushed`, tombstones, quarantine and healing.
- A pushed row is tested to carry its owner, which is the check that catches the cross-account write class.
- A live integration test pushes, pulls, applies a remote edit, inserts a row from another device and refuses to resurrect a tombstone. It skips unless pointed at a throwaway project, because this repo enables email confirmation and there is no unattended sign-up path.
- One kind failing no longer stops the others: pulls and pushes are isolated per kind, the first failure is reported after the healthy kinds finish, and `scheduleSync` retries three times with a growing delay.
- A payload that will not decode is quarantined per row instead of throwing and blocking the whole kind.
- Signed-out rows are adopted only after a pull proves the account is empty on the server, so a fresh device cannot push leftovers over existing rows.
- A clean row always takes the server's copy, even with an older clock, which corrects a clock the server clamped.
- `kind` is validated in `SyncEngine.init`, because it becomes a PostgREST path and an RPC name.

### Notifications, telemetry and billing
- `Notify` installs a foreground delegate, maps provisional permission, validates hour and minute, refuses to schedule while denied, and `cancelAll` verifies through `cancel`.
- `cancel` compares a per-request generation token before removing, so a reminder re-scheduled under the same id is not torn down by an older cancellation. iOS has no predicate remove, so the residual window is the gap between the second read and the remove call.
- `Telemetry.configure` applies the app's stored consent, `setConsent` works before or after `configure`, and `identify` is gated by consent.
- `Telemetry.capture(error:)` reports non-fatals through PostHog, behind the same consent gate.
- `purchase()` maps Ask to Buy and SCA to `.pending` instead of a generic failure.
- `identify` returns whether the identity was applied.
- `purchase()` and `restore()` both require the RevenueCat identity to match the signed-in account, and retry the login once if an earlier `identify` failed, so a network blip cannot block every future sale.
- `BillingError` is a `LocalizedError`, so a paywall shows a sentence instead of an error code.
- `hasLoadedEntitlement` distinguishes "not loaded" from "not subscribed", and a missing `premium` entitlement prints a diagnostic in debug.
- `loadOfferings()` throws `.noOffering` instead of returning an empty paywall, and the test-key check trims whitespace.

### Design
- Tabs stay mounted, so scroll position, text fields and nested navigation survive a switch. A tab mounts on first visit.
- `Theme` fonts scale through `UIFontMetrics`, so the whole app follows the text size setting.
- `positive` and `warning` are darkened to pass AA on the paper background, and `Color(hex:)` is public so a custom theme needs no copied maths.
- Haptics set `.ambient` with `.mixWithOthers` before starting the engine, so a tap no longer stops the user's music, and a failed Core Haptics play falls back to a plain impact.
- The tab bar has accessibility labels, a position value and selection traits.

### UXKit
- The notification primer clears `busy` after the system prompt resolves and disables "Not now" while it is in flight, so a tap cannot dismiss the cover out from under the prompt.
- Rating state keeps `installedAt` in its own key, so a decode failure cannot make a long-time user look like a day-one install, and `recordLaunch` counts once per day.
- CSV export writes a UTF-8 BOM and CRLF line endings, neutralizes a leading newline as well as `= + - @`, and builds the file off the main thread with a spinner.
- The feedback screen says how far over the limit the text is, and no longer blames the connection for a failure a retry will not fix.
- Tabs are identified by index, so two tabs with the same title no longer collide.

### Launch surface
- Onboarding has three pages and ends on a versioned consent gate. The consent version is stored, so changing the terms shows the gate again. Analytics is a separate, off-by-default choice.
- Analytics is applied only after the legal gate. A toggle left on during an abandoned onboarding stays off, so a MetricKit crash report cannot ship before the terms were accepted.
- The paywall renders `PaywallPlan` from the packages RevenueCat returned. Trial copy appears only for a confirmed eligible account. Cancelled, pending, failed and premium states each have their own screen.
- `Store.storekit` ships for local purchase tests, and `project.yml` wires it into the App scheme's run action, so `xcodegen` keeps it selected.
- MetricKit crash reports go through `Telemetry.capture(error:)`, so the existing consent gate holds. Only exception type, signal and a shortened termination reason leave the device; no call stack tree.
- `PushRegistrar` asks for permission first and only then calls `registerForRemoteNotifications`. A denied answer never reaches APNs and returns `.denied`, so a retry opens no prompt.
- Permission primers for camera and photos sit before the one-time system prompt. "Not now" reports nil and does not spend the prompt. The Face ID prompt comes from the app lock, which explains itself on the lock screen.
- Settings shows the current camera and photo status, plus a biometric lock that only appears when the device can evaluate biometry.
- The offline banner reads `NWPathMonitor` and starts online, so it cannot flash on a cold launch.
- What's New shows once per version and never on a first launch; onboarding marks the version seen.
- The developer menu compiles in every configuration so the sheet switch stays exhaustive; Settings shows its entry point only in `#if DEBUG` builds. It cannot change entitlement truth: premium stays what RevenueCat reported.
- `App/Localizable.xcstrings` is a String Catalog with English entries. `docs/setup/localization.md` covers adding a language.
- The widget gained a `WidgetConfigurationIntent` with Compact and Detailed layouts, so a user can change what it shows without an app update.
- ShellKit's `Router` compares the scheme and host case-insensitively, so a link is not lost to capitalisation before auth gets a chance to read it.
- The app lock opens when biometry is unavailable at appearance or after the app returns from the background, instead of stranding the user on a lock screen with no way out. It re-locks after the app goes to the background and covers the content while inactive, so the app switcher snapshot does not show it. Known limits: sheets are attached to the root and can present over the lock screen, and there is no passcode fallback.

### App
- `App/PrivacyInfo.xcprivacy` is a resource of the app target.
- The privacy manifest declares only the required-reason APIs the app uses: UserDefaults. The file timestamp and boot time entries were removed because no app code reads them, and the crash entry is now `CrashData` instead of `OtherDiagnosticData`, matching the MetricKit reporter and the App Store Connect answers.
- `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` are set.
- Library writes, deletes and reloads synced rows.
- Settings wires UXKit (rating, primer, export, feedback), NotifyKit, the analytics consent toggle and account management.
- `AppConfig` accepts empty analytics and billing keys, rejects placeholder values, and validates `SUPABASE_URL`.
- A corrupt database is moved aside once instead of crashing on every launch.
- Owner changes run in one ordered task with a last-writer-wins guard.
- The widget reads a snapshot from the App Group, renders a placeholder until the app publishes, and never throws on a corrupt file.
- The app publishes on launch, after an edit and on foreground, so a pull that arrives while the app was away still reaches the widget.
- The widget's deep link opens the Library tab before auth links reach AccountKit.
- `AppConfig` rejects an App Group id that does not start with `group.`, so a misconfigured widget fails at launch in debug instead of showing an empty state forever.
- The config rules moved to `AppConfigKit`, with eleven tests: missing keys, placeholders, URL shape, App Group shape, optional-off values, the optional policy links, and the release test-key rule. The app turns a load failure into one readable message at launch.

### Widget
- Six `SharedStore` tests cover the round trip, newest-write-wins, a corrupt file, `clear`, a missing group and every `TimelinePlan` branch.
- The widget builds in CI with the app, so the `WidgetExtension` target and the extension embedding are checked on every run.

### ShellKit
- Fifteen tests cover the legal consent version, the What's New first-launch and version rules, and the router: widget and paywall links, case-insensitive scheme and host, auth callbacks left to AccountKit, and a foreign scheme reported as not handled.
- The shell logic lives in a package rather than the app target, so the tests run without launching the app and its placeholder config.

### Backend
- `delete-account` no longer reads `posthog_identity_mappings`. Migration `20270101000500` revokes client writes on it.
- `delete-account` authenticates with `admin.auth.getUser(token)`. The decoded-payload path only serves a replay of a recorded deletion.
- An analytics outage no longer blocks account deletion.
- `purge-unverified-accounts` skips any account with a live entitlement.
- `upsert_<kind>_lww` skips rows the table would reject, so one bad id cannot wedge a batch.
- Two pgTAP files cover the schema: LWW rules, profile scoping, the entitlement view, feedback, direct item inserts, and the ungranted operations (anon reads, client entitlement writes, analytics mapping writes, anon RPC).
- `delete-account` accepts a replay only when the requested operation id is recorded for that same account.
- `purge-unverified-accounts` follows the newest-first listing until it reaches users inside the window, instead of stopping at 10,000 accounts.
- `account_deletion_operations` has a retention path: a delete grant, an index on `created_at`, and a prune step controlled by `DELETION_LOG_RETENTION_DAYS`.
- The copyable `items` migration is safe to re-apply, and so are the base migrations: tables, sequences, policies, views, functions and triggers use `if not exists`, `drop ... if exists` or `create or replace`.
- `delete-account` removes storage objects under `<userId>/` in the buckets named by `DELETION_BUCKETS`, after the auth user is deleted and without changing the reported outcome. `docs/setup/supabase.md` covers the path convention and the bucket policy.
- The deletion replay path rejects an expired token. The gateway still verifies the signature, and the code comment now states that instead of implying an unverified token is trusted.

### Tooling
- `tools/rename.py` rewrites the product name, bundle ids, URL scheme and display name, plus any App Group derived from the bundle id, refuses a dirty tree, and verifies no template value survives.
- CI runs on pull requests, cancels superseded runs, has job timeouts, uploads build logs on failure, and uses current action versions. Package jobs retry `simctl` before failing, because CoreSimulator can stall on a cold runner.
- Dependabot checks GitHub Actions weekly. Changes that touch a workflow arrive as a PR, so CI still runs them.
- `docs/launch/device-qa.md` is the physical-device pass. It covers every item in the open findings below with steps and expected results.

## Open findings

Everything left needs a Mac, a signed build, or real service keys. Run [launch/device-qa.md](launch/device-qa.md); each item below is a section in it.

### Needs a Mac or a device
- RevenueCat purchase, restore and Ask to Buy with real keys, and `Store.storekit` loading once it is selected in the scheme.
- PostHog delivery and opt-out behaviour, including whether a MetricKit diagnostic arrives after consent.
- Sign in with Apple on a real Apple ID, including the nonce round trip.
- The first real run of the sync integration test.
- The App Group actually crossing processes from the app to the widget.
- The widget gallery, the `WidgetLayout` editor, the accent tint, and `.containerBackground` in dark mode and vibrant rendering.
- Whether a reload published while the app is backgrounded reaches an installed widget.
- Onboarding at large Dynamic Type and with reduce motion on.
- The camera, photo and Face ID prompts on a device that has that hardware.
- APNs registration returning a token, which needs the Push Notifications capability and a real team.
- Face ID or Touch ID on a device with an enrolled biometric.
- The offline banner across a real network transition.

## Patterns worth copying from other projects

Found while looking for earlier art. Each is a real file, not a suggestion invented here.

- **Tab bars that keep state:** `mikecann/poddle` `App/RootView.swift` (MIT) mounts a tab on first visit and then keeps it, with `.allowsHitTesting` and `.accessibilityHidden` per tab. `shifting-labs/shifting` goes further and parks a hidden tab in its own hosting controller so it stops re-laying out. The template now does the first part.
- **Dynamic Type for a token system:** `microsoft/fluentui-apple` `UIFont+Extensions.swift` (MIT) resolves a token to the nearest `Font.TextStyle` and scales through `UIFontMetrics`. Take the resolver, not the package. `Font.custom(_:size:relativeTo:)` is the one-liner when a system design is enough.
- **A settings screen:** `poddle` `SettingsView.swift` orders account, sync, import and export, feedback, preferences, notifications, your data, then version. `shifting` `SettingsHome.swift` shows the permission-aware row pattern, including `UIApplication.openNotificationSettingsURLString` and a refresh on `scenePhase`.
- **Template renaming:** `JohnSundell/SwiftPlate` `main.swift` (MIT) is the token-replacement mechanism. For structured edits, fastlane's `update_app_identifier`, `update_app_group_identifiers` and `update_url_schemes` actions parse the plist and project instead of using `sed`. Since this template uses XcodeGen, the rename is mostly `project.yml`, which is what `tools/rename.py` edits.
- **`captureException` and MetricKit:** `PostHog/posthog-ios` `PostHogSDK.swift` (MIT) confirms `captureException` respects opt-out, so the existing consent gate already covers it. `duckduckgo/apple-browsers` `HangMetricsSubscriber.swift` (Apache-2.0) shows the minimal MetricKit subscriber.
- **StoreKit without a sandbox account:** `RevenueCat/purchases-ios` ships a `.storekit` file and a shared scheme that references it, plus `PaywallView` and `CustomerCenterView` usage in `SampleCat`. XcodeGen does not emit the scheme's `StoreKitConfigurationFileReference`, so that part is manual.
- **Cheaper iOS CI:** `duckduckgo/apple-browsers` `.github/workflows/ios_pr_checks.yml` (Apache-2.0) builds app and packages in one macOS job, caches `SourcePackages` keyed on `Package.resolved`, and uploads `.xcresult` on failure. A macOS job per package for one template is more expensive than it needs to be.

## What the public comparison says is missing

The first comparison listed eight gaps. This pass closed five of them:

- Localization: `App/Localizable.xcstrings` plus `docs/setup/localization.md`.
- A local StoreKit configuration: `Store.storekit`, selected in the scheme.
- Onboarding, What's New and a developer menu as screens.
- A configurable widget with App Intents.
- A paywall built from the packages, with trial eligibility, restore and pending states.

Still open, ranked by cost to a new production app:

1. Dashboard-editable paywalls. RevenueCat Paywalls moves price-copy tests out of app releases. The template has a code paywall, which is the cheaper starting point but not the same thing.
2. Dependency injection and snapshot tests for sync clocks, the billing queue and the paywall.
3. Lint, format and Danger gates.
4. Feature flags for a remote kill switch.
5. A TestFlight upload path.
6. Referral attribution and a reward ledger. `docs/patterns/referral.md` covers the shape; the template ships only the share row, because the reward rule is a product decision.
