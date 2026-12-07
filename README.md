# Swift app template

A starting point for pure SwiftUI iOS apps, distilled from Tempo. It has accounts, local-first sync, subscriptions, analytics, notifications, a Supabase backend, and Tempo's motion and haptics. The UI layer is swappable: each app supplies its own `Theme`.

CI compiles everything on every push and pull request: `App` and `TimerWidget` through XcodeGen, all 8 packages against an iOS simulator, and the Supabase migrations with pgTAP. That proves the code compiles. It does not prove the app works: the demo never starts a Live Activity, schedules a notification, opens the feedback screen or writes a synced row, so those paths are compiled but unexercised. `// VERIFY:` marks the API assumptions a compiler cannot settle.

## Layout

| Path | What it is |
|---|---|
| `App/` | Demo app: launch intro, sliding tab shell, profile tab with sign in, sign out and delete account. Start here. |
| `Packages/DesignKit` | `Theme` protocol and Tempo default, `Motion` tokens, button styles, CoreHaptics engine, `LaunchIntro`, `SlidingTabShell` |
| `Packages/AccountKit` | supabase-swift client, email and Apple sign in, password reset deep links, session fence, account deletion |
| `Packages/DataKit` | GRDB local store tagged by account, last-write-wins sync engine |
| `Packages/BillingKit` | RevenueCat wrapper; the `premium` entitlement is the only source of premium |
| `Packages/TelemetryKit` | PostHog wrapper; off until consent, events only through your own enum |
| `Packages/NotifyKit` | Local notifications with confirmed cancellation |
| `Packages/UXKit` | Rating prompt, notification primer, data export, feedback screen |
| `Packages/TimerActivityKit` + `Widget/` | Optional Live Activity for a running timer: lock screen, Dynamic Island, Pause/Resume/End buttons |
| `supabase/` | Migrations, edge functions (`delete-account`, `revenuecat-webhook`, `purge-unverified-accounts`), pgTAP test |
| `docs/setup/` | Dashboard steps for Supabase, Resend, RevenueCat, PostHog and Apple, plus a launch checklist |
| `docs/launch/` | Release checklist, App Store Connect answer templates, export compliance, privacy label answers |
| `docs/legal/` | Privacy policy and terms templates, data flow inventory, subprocessors, publish script (templates, not legal advice) |
| `docs/patterns/` | Onboarding and paywall patterns |
| `docs/LESSONS.md`, `docs/SECURITY.md` | 40 lessons from Tempo bugs; pre-launch security checklist and audit prompt |
| `docs/REVIEW.md` | What six code reviews found, what was fixed, and what is still open |
| `docs/workflow/`, `.github/`, `.claude/agents/`, `CLAUDE.md` | Agent workflow, PR template, SwiftUI reviewer and test-writer agents |
| `tools/asc.py` | App Store Connect API client |
| `CONTRACT.md` | The shared interfaces every package follows |

## Start a new app

1. Copy this folder, then run the rename script instead of editing ids by hand: `python3 tools/rename.py --name MyApp --bundle-id com.you.myapp --dry-run`, then again without `--dry-run`. It rewrites the product name, bundle ids, App Group, URL scheme and display name, and checks that no template value survives.
2. Follow `docs/setup/checklist.md` for the online services.
3. Follow `App/README.md` to create the Xcode project and add the local packages.
4. Replace `TempoTheme` with your own `Theme`, the logo in `LaunchIntro`, and the placeholder tabs.
5. Fill the `{{PLACEHOLDERS}}` in `docs/legal/` and `docs/launch/`, then publish the policies.
6. For each type you sync, add a `SyncRecord` struct and copy `supabase/migrations/20270101000100_items_sync.sql` with the table renamed.

## What not to change without reason

These rules come from Tempo bugs, so keep them:

- Local data is tagged with the owner account and never shown to, or pushed for, another account.
- The server refuses rows owned by another account and clamps client clocks to now plus 5 minutes.
- Deletes are tombstones, so an old device cannot bring a row back.
- Account deletion returns `deleted`, `not_deleted` or `unknown`. The app never guesses, and it keeps local data on `unknown`.
- Premium comes only from the RevenueCat entitlement, never from a stored flag.
- After cancelling a notification, NotifyKit re-reads the pending list to confirm it is gone.
