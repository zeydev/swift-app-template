# Review pass

Seven reviewers went over the template: six code reviews (app and widget, AccountKit, BillingKit plus TelemetryKit plus NotifyKit, DataKit plus TimerActivityKit, UXKit plus DesignKit, Supabase backend) and one comparison against published SwiftUI templates.

CI proves the code compiles and the unit tests pass. It does not prove behaviour on a device. Findings marked OPEN are not fixed.

## Fixed in this pass

### Account and session
- Session restore no longer looks like a sign-out. `AccountService` seeds `userId` from the stored session and exposes `isRestoringSession`; the app ignores the first nil.
- Sign-up while signed in clears `userId` when no session comes back.
- Account deletion clears the local session even if `/logout` fails, so a deleted user cannot stay signed in and keep syncing.
- Deletion replay parses `not_deleted` at status 200, which is how the function answers a retry.
- `cancelPasswordRecovery()` exists, and the profile screen now has a new-password screen and shows `linkError`.
- The Apple display name writes to `profiles` with `update`, matching the grants. The old `upsert` needed an insert policy the table does not have.

### Local store and sync
- Every pushed row now carries `user_id`, so the server's cross-account check is live instead of dead code. A push that races an account switch fails with 42501 instead of writing into the new account.
- `write()` reads the owner inside the transaction and `setOwner()` publishes it under the same lock, so a save cannot land under the previous owner.
- `observe()` returns `AsyncStream<[T]>` and finishes when the owner changes. It cannot stream the previous account's rows.
- Ties now go to the server on both sides, so two devices converge. `Int64.max` clamps instead of trapping.
- Quarantine is reversible: a newer app version retries flagged rows and clears the flag when they decode.

### Timer and notifications
- `drain(activityId:)` removes only the matching taps. A nil id no longer wipes the queue.
- The queue reports `isShared` and asserts when the App Group suite is missing.
- `Notify` installs a foreground delegate, maps provisional permission, validates hour and minute, refuses to schedule while denied, and `cancelAll` verifies through `cancel`.
- Core Haptics still has no `AVAudioSession` setup. See OPEN.

### Telemetry and billing
- `configure` applies the app's stored consent instead of forcing opt-out, and `setConsent` works before or after `configure`.
- `identify` is gated by consent, remembers the id, and applies it on the next opt-in.
- `isEnabled` reports whether an event would actually leave the device.

### App and widget
- `App/App.entitlements` and `Widget/TimerWidget.entitlements` declare the App Group, and `project.yml` grants it to both targets. Without it the lock-screen tap queue silently used per-process defaults.
- `App/PrivacyInfo.xcprivacy` and `Widget/PrivacyInfo.xcprivacy` are resources of their targets, so regenerating the project cannot drop them.
- `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` are set for both targets. The extension's bundle version used to expand to nothing, which fails a device install.
- The demo now has a Focus tab that starts, pauses and ends a Live Activity, and drains lock-screen taps on foreground.
- The Library tab writes, deletes and reloads `Item` rows, which exercises `LocalStore` and `scheduleSync`.
- `scenePhase` drives the tap replay and a foreground sync.
- Owner changes run in one ordered task with a last-writer-wins guard.
- `AppConfig` accepts empty analytics and billing keys, rejects placeholder values, and validates `SUPABASE_URL`.
- A corrupt database is moved aside once instead of crashing on every launch.

### Backend
- `delete-account` no longer reads `posthog_identity_mappings`. A client-writable `distinct_id` fed a service-role PostHog bulk delete, so one user could destroy another person's analytics data. Migration `20270101000500` revokes client writes on that table.
- `delete-account` authenticates with `admin.auth.getUser(token)`. The decoded-payload path now only serves a replay of a recorded deletion.
- An analytics outage no longer blocks account deletion. App Review requires in-app deletion to work.
- `purge-unverified-accounts` skips any account with a live entitlement, so it cannot delete a paying customer.
- `upsert_<kind>_lww` skips rows the table would reject, so one bad id cannot wedge syncing for every row behind it.

### Tooling
- CI runs on pull requests, cancels superseded runs, has job timeouts, uploads build logs on failure, and uses current action versions.

## Open findings

### Highest impact
1. **`SlidingTabShell` remounts the selected tab.** `.id(selection)` resets scroll position, `@State`, text fields and any inner `NavigationStack` on every tab switch. Keep all tabs mounted and drive offset and opacity per index. `Packages/DesignKit/Sources/DesignKit/SlidingTabShell.swift:37`.
2. **No Dynamic Type.** `Theme.body(size:)` and `display(size:)` return fixed point sizes, so every label in DesignKit and UXKit ignores the text size setting. `Packages/DesignKit/Sources/DesignKit/Theme.swift:29`.
3. **Haptics can stop the user's music.** `HapticEngine.boot()` never sets an `AVAudioSession` category, so the first haptic activates a solo audio session. Set `.ambient` with `.mixWithOthers`. `Packages/DesignKit/Sources/DesignKit/HapticEngine.swift:80`.
4. **A failed haptic is silent.** `play()` only falls back when Core Haptics is unsupported, not when `fire()` fails, and does not retry `engine.start()` before building a player. `HapticEngine.swift:63`.
5. **Pause and resume race.** `TimerActivityController.pause()` and `resume()` read `activity.content.state` outside the update chain. A pause then resume within a second can read stale state and no-op. Keep the authoritative state inside the serializer. `Packages/TimerActivityKit/Sources/TimerActivityKit/TimerActivityController.swift:48`.
6. **An ended activity is treated as live.** `running()` does not check `activityState`, so updates after a swipe-away or expiry are silent no-ops and nothing re-requests the activity. `TimerActivityController.swift:32`.
7. **Invite and email-change links fail.** `handleOpenURL` verifies every non-recovery token as `.email`, but Supabase needs the `type` from the link. `Packages/AccountKit/Sources/AccountKit/AccountService.swift:118`.
8. **Deleted-account data stays on the device.** On `.deleted` the app signs out but leaves the rows under the deleted owner, unreachable and never counted by `localLeftoverCount()`. Add a delete-by-owner to `LocalStore`.
9. **Billing can attach a purchase to the anonymous RevenueCat id.** `identify` swallows a failed `logIn`, and the webhook ignores non-UUID ids, so the purchase grants premium locally and never reaches `user_entitlements`. `Packages/BillingKit/Sources/BillingKit/BillingService.swift:68`.
10. **Purchases that need approval look like failures.** `purchase()` maps only `userCancelled`. Ask to Buy and SCA throw `paymentPendingError`, which the UI reports as a generic failure. `BillingService.swift:104`.

### Medium
- Compose and card contrast: `positive` is 3.76:1 and `warning` is 3.45:1 on the paper background. Both fail AA for body text. Add text-specific tokens or darken them.
- `Color(hex:)` is internal, so an app cannot define its own theme without copying the hex maths.
- `TabItem.id` is the title, so two tabs with the same title collide. Direction is only set by bar taps, so a programmatic selection slides the wrong way.
- Feedback maps every error to "check your connection", including 401 and RLS denials, and the send button greys out with no explanation once the text is over 5000 characters.
- `NotificationPrimer` never resets `busy`, and "Not now" stays enabled while the system prompt is in flight.
- Rating state resets `installedAt` to now when the stored blob fails to decode, and `recordLaunch` is not idempotent within a day.
- CSV export has no UTF-8 BOM, joins rows with `\n` instead of `\r\n`, and misses a leading `\n` in the formula guard.
- The sync clock clamp is server-side only, so a device with a fast clock ignores remote edits to its own rows until real time catches up.
- Sign-in adoption decides from local rows only. On a fresh device it can push signed-out rows over an account that already has rows remotely. Decide from the first pull.
- Any single non-row error still aborts the whole sync loop for every kind, with no backoff. Classify permanent errors and quarantine the offending row.
- The widget's `compactTrailing` reuses the full timer, so long sessions truncate in the Dynamic Island.
- The app has no unit test target and `project.yml` defines no test action for the `App` scheme.
- The page walk in `purge-unverified-accounts` stops at 10,000 users and GoTrue lists newest first, so old abandoned accounts are never reached.
- Storage objects do not cascade from `auth.users`. The moment a bucket is added, deletion leaves files behind while reporting `deleted`.
- `verify_jwt` in `config.toml` only applies through `supabase functions deploy`. A dashboard deploy flips the revenue webhook and the purge job to JWT-verified and both start returning 401.
- pgTAP covers the upsert and one cross-user select. It does not test direct cross-user insert or update, profiles, the entitlement view, feedback, or anon rejection.
- Migrations are not idempotent, yet the docs say to copy one to add a table.
- `account_deletion_operations` has no retention path and no delete grant.

### Low
- Two stale `VERIFY:` comments remain in `TelemetryKit`.
- `kind` is interpolated into PostgREST paths and RPC names. Validate it in `SyncEngine.init`.
- `start()` swallows the ActivityKit request error, so "Live Activities off" reads the same as success.
- `cancel` can delete a newer reminder with the same id after a reschedule.
- Test coverage: no store tests for owner scoping, adoption, `markPushed` or quarantine, no serializer test, and the old `drain` test asserted the wipe bug.

## What the public comparison adds

Ranked by cost to a new production app:

1. No crash reporting, while `docs/LESSONS.md` already says to add it. PostHog ships `captureException`.
2. No String Catalog and no Dynamic Type, which is expensive to retrofit after the screens exist.
3. The paywall is hand-built. RevenueCat Paywalls edits it from the dashboard, and a `.storekit` file removes the sandbox account from simulator testing.
4. No dependency injection or snapshot tests for the logic that most needs them: sync clocks, the billing queue, the paywall.
5. No lint, format or Danger gate in CI.
6. The CI matrix runs eight macOS jobs for what one job can do, at roughly ten times the per-minute cost of Linux.
7. No push, so a suspended app cannot flip its own Live Activity.
8. Onboarding, What's New, Settings and a developer menu are docs, not screens.
9. No feature flags, so no remote kill switch.
10. No TestFlight upload path.

Where this template leads the public set: a tested Supabase backend with RLS, a `security invoker` RPC, clock clamping and tombstones; deletion modelled as `deleted`, `not_deleted` or `unknown` with an idempotency record; consent-gated, allowlisted analytics; a Live Activity with a durable tap queue; notification cancel that re-reads the pending list; release-build refusal of RevenueCat test keys; and legal plus App Store artefacts.

Architectural notes worth taking seriously:
- One `payload` and one clock per row means concurrent field edits lose silently. Point-Free's SQLiteData does per-column timestamps. Either accept whole-record wins and say so, or move the clock into the payload.
- Packages split by vendor rather than domain couple AccountKit and DataKit through one supabase-swift pin.
- The template pins supabase-swift v2 and `swift-tools-version: 5.10` while PostHog 4.x and supabase-swift v3 need Xcode 26 and Swift 6.2. Plan that migration as a task, not a version bump.

## Needs a device

None of this can be settled by a compiler or a simulator:

- Whether a lock-screen Pause, Resume or End runs in the app process or the widget's, and whether the queued tap reaches the app after a cold launch.
- Whether the Dynamic Island count-up aligns once overtime starts.
- Whether the second `staleDate` boundary ever renders after the app is backgrounded.
- RevenueCat purchase, restore and Ask to Buy with real keys.
- PostHog delivery and opt-out behaviour.
- Sign in with Apple on a real Apple ID, including the nonce round trip.
- The App Group actually crossing processes.
