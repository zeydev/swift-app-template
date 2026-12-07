# Review pass

Seven reviewers went over the template: six code reviews (app and widget, AccountKit, BillingKit plus TelemetryKit plus NotifyKit, DataKit plus TimerActivityKit, UXKit plus DesignKit, Supabase backend) and one comparison against published SwiftUI templates.

CI proves the code compiles and the unit tests pass. It does not prove behaviour on a device. Findings marked OPEN are not fixed.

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

### Timer
- `drain(activityId:)` removes only the matching taps. A nil id no longer wipes the queue.
- The queue reports `isShared` and asserts when the App Group suite is missing.
- Pause and resume do their read-modify-write inside the update chain, so a pause followed by a resume cannot read stale state.
- `running()` checks `activityState`, so an ended activity is not treated as live. `update()` drops a dead id and `reconcile(keeping:)` ends orphans at launch.
- `start()` logs the ActivityKit request failure instead of swallowing it.

### Notifications, telemetry and billing
- `Notify` installs a foreground delegate, maps provisional permission, validates hour and minute, refuses to schedule while denied, and `cancelAll` verifies through `cancel`.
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

### App and widget
- `App/App.entitlements` and `Widget/TimerWidget.entitlements` declare the App Group, and `project.yml` grants it to both targets.
- `App/PrivacyInfo.xcprivacy` and `Widget/PrivacyInfo.xcprivacy` are resources of their targets.
- `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` are set for both targets.
- Focus starts, pauses and ends a Live Activity and drains lock-screen taps on foreground.
- Library writes, deletes and reloads synced rows.
- Settings wires UXKit (rating, primer, export, feedback), NotifyKit, the analytics consent toggle and account management.
- `AppConfig` accepts empty analytics and billing keys, rejects placeholder values, and validates `SUPABASE_URL`.
- A corrupt database is moved aside once instead of crashing on every launch.
- Owner changes run in one ordered task with a last-writer-wins guard.

### Backend
- `delete-account` no longer reads `posthog_identity_mappings`. Migration `20270101000500` revokes client writes on it.
- `delete-account` authenticates with `admin.auth.getUser(token)`. The decoded-payload path only serves a replay of a recorded deletion.
- An analytics outage no longer blocks account deletion.
- `purge-unverified-accounts` skips any account with a live entitlement.
- `upsert_<kind>_lww` skips rows the table would reject, so one bad id cannot wedge a batch.
- A second pgTAP file covers the rest of the schema: profile scoping, the entitlement view, feedback, direct item inserts, and the ungranted operations (anon reads, client entitlement writes, analytics mapping writes, anon RPC).
- `delete-account` accepts a replay only when the requested operation id is recorded for that same account.
- `purge-unverified-accounts` follows the newest-first listing until it reaches users inside the window, instead of stopping at 10,000 accounts.
- `account_deletion_operations` has a retention path: a delete grant, an index on `created_at`, and a prune step controlled by `DELETION_LOG_RETENTION_DAYS`.
- The copyable `items` migration is safe to re-apply.

### Tooling
- `tools/rename.py` rewrites the product name, bundle ids, App Group, URL scheme and display name, refuses a dirty tree, and verifies no template value survives.
- CI runs on pull requests, cancels superseded runs, has job timeouts, uploads build logs on failure, and uses current action versions.

## Open findings

Everything below needs either a device, a design decision, or is a documented limitation.

### Needs a device or a decision
1. **The widget's compact timer can truncate in the Dynamic Island** on long sessions. A compact mode without an hours field is the fix; only a device shows whether it fits.
2. **Storage objects do not cascade from `auth.users`.** The moment a bucket is added, deletion leaves files behind while still reporting `deleted`. Add a bucket delete plus storage policies, or document the gap.
3. **The App target has no unit tests.** The clean fix is a small `AppConfig` package, not a hosted test target on a generated project.
4. **The ordered base migrations are one-shot.** The copyable `items` migration is now re-appliable; the four base files are not, which avoids churn in SQL that has already been verified against a fresh database.
5. **`Notify.cancel` can delete a newer reminder** scheduled with the same id between the removal and the re-read. A generation token in `userInfo` would fix it.
6. **Reps use wall-clock elapsed.** A clock change mid-session distorts the number. Documented, not corrected.
7. **`delete-account` still accepts a decoded, unverified token for a replay**, now bound to the exact operation id belonging to that account. That path cannot delete anything; a JWKS check would remove the exception entirely.

### Needs a Mac or a device
- Whether a lock-screen Pause, Resume or End runs in the app process or the widget's, and whether the queued tap reaches the app after a cold launch.
- Whether the Dynamic Island count-up aligns once overtime starts.
- Whether the second `staleDate` boundary renders after the app is backgrounded.
- RevenueCat purchase, restore and Ask to Buy with real keys.
- PostHog delivery and opt-out behaviour.
- Sign in with Apple on a real Apple ID, including the nonce round trip.
- The App Group actually crossing processes.
- The first real run of the sync integration test.

## Patterns worth copying from other projects

Found while looking for earlier art. Each is a real file, not a suggestion invented here.

- **Tab bars that keep state:** `mikecann/poddle` `App/RootView.swift` (MIT) mounts a tab on first visit and then keeps it, with `.allowsHitTesting` and `.accessibilityHidden` per tab. `shifting-labs/shifting` goes further and parks a hidden tab in its own hosting controller so it stops re-laying out. The template now does the first part.
- **Dynamic Type for a token system:** `microsoft/fluentui-apple` `UIFont+Extensions.swift` (MIT) resolves a token to the nearest `Font.TextStyle` and scales through `UIFontMetrics`. Take the resolver, not the package. `Font.custom(_:size:relativeTo:)` is the one-liner when a system design is enough.
- **A settings screen:** `poddle` `SettingsView.swift` orders account, sync, import and export, feedback, preferences, notifications, your data, then version. `shifting` `SettingsHome.swift` shows the permission-aware row pattern, including `UIApplication.openNotificationSettingsURLString` and a refresh on `scenePhase`.
- **Template renaming:** `JohnSundell/SwiftPlate` `main.swift` (MIT) is the token-replacement mechanism. For structured edits, fastlane's `update_app_identifier`, `update_app_group_identifiers` and `update_url_schemes` actions parse the plist and project instead of using `sed`. Since this template uses XcodeGen, the rename is mostly `project.yml`, which is what `tools/rename.py` edits.
- **`captureException` and MetricKit:** `PostHog/posthog-ios` `PostHogSDK.swift` (MIT) confirms `captureException` respects opt-out, so the existing consent gate already covers it. `duckduckgo/apple-browsers` `HangMetricsSubscriber.swift` (Apache-2.0) shows the minimal MetricKit subscriber, including `processPastPayloads()` on launch and foreground.
- **StoreKit without a sandbox account:** `RevenueCat/purchases-ios` ships a `.storekit` file and a shared scheme that references it, plus `PaywallView` and `CustomerCenterView` usage in `SampleCat`. XcodeGen does not emit the scheme's `StoreKitConfigurationFileReference`, so that part is manual.
- **Cheaper iOS CI:** `duckduckgo/apple-browsers` `.github/workflows/ios_pr_checks.yml` (Apache-2.0) builds app and packages in one macOS job, caches `SourcePackages` keyed on `Package.resolved`, and uploads `.xcresult` on failure. Ten parallel macOS jobs for one template is more expensive than it needs to be.

## What the public comparison says is missing

Ranked by cost to a new production app:

1. Localization. There is no String Catalog, and retrofitting one touches every string.
2. Dashboard-editable paywalls. RevenueCat Paywalls plus a `.storekit` file removes a sandbox account and an app update from every price-copy test.
3. Dependency injection and snapshot tests for sync clocks, the billing queue and the paywall.
4. Lint, format and Danger gates.
5. Push, so a suspended app can flip its own Live Activity.
6. Onboarding, What's New and a developer menu as screens rather than docs.
7. Feature flags for a remote kill switch.
8. A TestFlight upload path.

