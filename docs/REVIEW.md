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

### Local store and sync
- Every pushed row carries `user_id`, so the server's cross-account check is live. A push that races an account switch fails with 42501 instead of writing into the new account.
- `write()` reads the owner inside the transaction and `setOwner()` publishes it under the same lock, so a save cannot land under the previous owner.
- `observe()` returns `AsyncStream<[T]>` and finishes when the owner changes.
- Ties go to the server on both sides, so two devices converge. `Int64.max` clamps instead of trapping.
- Quarantine is reversible: a newer app version retries flagged rows and clears the flag when they decode.
- Five store tests cover adoption, owner isolation, `markPushed`, tombstones, quarantine and healing.
- A pushed row is tested to carry its owner, which is the check that catches the cross-account write class.
- A live integration test pushes, pulls, applies a remote edit, inserts a row from another device and refuses to resurrect a tombstone. It skips unless pointed at a throwaway project, because this repo enables email confirmation and there is no unattended sign-up path.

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

### Tooling
- `tools/rename.py` rewrites the product name, bundle ids, App Group, URL scheme and display name, refuses a dirty tree, and verifies no template value survives.
- CI runs on pull requests, cancels superseded runs, has job timeouts, uploads build logs on failure, and uses current action versions.

## Open findings

### Highest impact
1. **A stalled Apple sheet can block the fence.** The bridge never cancels the previous controller and has no cancellation handler, so one unresolved Apple request stalls every later sign-in and sign-out. `AccountService.swift:265`.
2. **The sign-in generation bumps after the fence releases.** A queued sign-out can see the pre-bump value and delete the session that just succeeded. `AccountService.swift:210`.
3. **A device with a fast clock ignores remote edits to its own rows** until real time catches up. The server clamps; the client does not mirror the clamp.
4. **Sign-in adoption decides from local rows only.** On a fresh device it can push signed-out rows over an account that already has rows remotely. Decide from the first pull instead.
5. **One non-row sync error still aborts every kind**, with no backoff. Classify permanent errors and quarantine the offending row.
6. **`delete-account` verifies only a recorded operation for a decoded, unverified token.** Acceptable because that path never deletes, but a signature check via JWKS would remove the exception.

### Medium
- The widget's `compactTrailing` reuses the full timer, so long sessions truncate in the Dynamic Island.
- Feedback maps every error to "check your connection", including 401 and RLS denials, and the send button greys out with no explanation past 5000 characters.
- `NotificationPrimer` never resets `busy`, and "Not now" stays enabled while the system prompt is in flight.
- Rating state resets `installedAt` to now when the stored blob fails to decode, and `recordLaunch` is not idempotent within a day.
- CSV export has no UTF-8 BOM, joins rows with `\n` instead of `\r\n`, and misses a leading `\n` in the formula guard. A large export writes on the main thread.
- `TabItem.id` is the title, so two tabs with the same title collide.
- The app has no unit test target and no test action in the `App` scheme. The clean fix is a small `AppConfig` package rather than a hosted test target.
- The page walk in `purge-unverified-accounts` stops at 10,000 users and GoTrue lists newest first, so old abandoned accounts are never reached.
- Storage objects do not cascade from `auth.users`. The moment a bucket is added, deletion leaves files behind while reporting `deleted`.
- `verify_jwt` in `config.toml` only applies through `supabase functions deploy`. A dashboard deploy makes the revenue webhook and the purge job return 401.
- pgTAP covers the upsert and one cross-user select. It does not test direct cross-user insert or update, profiles, the entitlement view, feedback, or anon rejection.
- Migrations are not idempotent, yet the docs say to copy one to add a table.
- `account_deletion_operations` has no retention path and no delete grant.

### Low
- `kind` is interpolated into PostgREST paths and RPC names. Validate it in `SyncEngine.init`.
- `cancel` can delete a newer reminder with the same id after a reschedule.
- Two stale `VERIFY:` comments remain in `TelemetryKit`.
- The sync clock and wall-clock timer are both documented assumptions, not corrected ones.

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

## Needs a device

None of this can be settled by a compiler or a simulator:

- Whether a lock-screen Pause, Resume or End runs in the app process or the widget's, and whether the queued tap reaches the app after a cold launch.
- Whether the Dynamic Island count-up aligns once overtime starts.
- Whether the second `staleDate` boundary renders after the app is backgrounded.
- RevenueCat purchase, restore and Ask to Buy with real keys.
- PostHog delivery and opt-out behaviour.
- Sign in with Apple on a real Apple ID, including the nonce round trip.
- The App Group actually crossing processes.
