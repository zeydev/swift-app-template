# Swift app template

A starting point for pure SwiftUI iOS apps: accounts, local-first sync, subscriptions, analytics, notifications, a settings screen, and a Supabase backend. It also ships the launch surface most templates skip: a three-page onboarding with a versioned consent gate, a real paywall with trial eligibility, remote push registration, MetricKit crash reports, permission primers, a biometric lock, an offline banner, What's New, a debug-only developer menu, a String Catalog, and a widget the user can configure. The UI layer is swappable, so each app supplies its own `Theme`.

CI compiles everything on every push and pull request: `App` and the widget through XcodeGen, all 10 packages against an iOS simulator, and the Supabase migrations with pgTAP. That proves the code compiles. It does not prove the app works: the demo never signs in, schedules a notification, opens the feedback screen or syncs against a real project, so those paths are compiled but unexercised. `// VERIFY:` marks the API assumptions a compiler cannot settle.

## Layout

| Path | What it is |
|---|---|
| `App/` | Demo app: launch intro, onboarding with consent, sliding tab shell, a local-first list, Settings, paywall, What's New, developer menu, and a URL router. Start here. |
| `Packages/DesignKit` | `Theme` protocol and `DefaultTheme`, `Motion` tokens, button styles, CoreHaptics engine, `LaunchIntro`, `SlidingTabShell` |
| `Packages/AccountKit` | supabase-swift client, email and Apple sign in, password reset deep links, session fence, account deletion |
| `Packages/DataKit` | GRDB local store tagged by account, last-write-wins sync engine |
| `Packages/BillingKit` | RevenueCat wrapper plus `PaywallPlan`, which turns packages into ordered, trial-aware rows; the `premium` entitlement is the only source of premium |
| `Packages/TelemetryKit` | PostHog wrapper and MetricKit crash reports; off until consent, events only through your own enum |
| `Packages/NotifyKit` | Local notifications with confirmed cancellation, plus APNs device-token registration |
| `Packages/UXKit` | Rating prompt, notification and system permission primers, biometric lock, offline banner, remote image, data export, feedback screen |
| `Packages/SharedStore` | App Group snapshot store and `WidgetBridge`, shared by the app and the widget |
| `Packages/AppConfigKit` | Reads and validates the Info.plist config keys |
| `Packages/ShellKit` | App-shell logic with tests: the legal consent gate, the What's New gate, and the URL router |
| `Widget/` | Home screen widget: small, medium and lock screen rectangular, with compact and detailed layouts chosen from the widget gallery |
| `supabase/` | Migrations, edge functions (`delete-account`, `revenuecat-webhook`, `purge-unverified-accounts`), pgTAP tests |
| `docs/setup/` | Dashboard steps for Supabase, Resend, RevenueCat, PostHog and Apple, plus a launch checklist |
| `docs/launch/` | Release checklist, App Store Connect answer templates, export compliance, privacy label answers |
| `docs/legal/` | Privacy policy and terms templates, data flow inventory, subprocessors, publish script (templates, not legal advice) |
| `docs/patterns/` | Onboarding, paywall, widget, referral and Live Activity patterns, including a removed sample you can restore |
| `docs/LESSONS.md`, `docs/SECURITY.md` | Lessons learned building the template; pre-launch security checklist and audit prompt |
| `docs/REVIEW.md` | What the code reviews found, what was fixed, and what is still open |
| `docs/workflow/`, `.github/`, `.claude/agents/`, `CLAUDE.md` | Agent workflow, PR template, SwiftUI reviewer and test-writer agents |
| `tools/asc.py` | App Store Connect API client |
| `CONTRACT.md` | The shared interfaces every package follows |

## Start a new app

1. Copy this folder, then run the rename script instead of editing ids by hand: `python3 tools/rename.py --name MyApp --bundle-id com.you.myapp --dry-run`, then again without `--dry-run`. It rewrites the product name, bundle ids, URL scheme and display name, and checks that no template value survives.
2. Follow `docs/setup/checklist.md` for the online services.
3. Follow `App/README.md` to create the Xcode project and add the local packages.
4. Replace `DefaultTheme` with your own `Theme`, the logo in `LaunchIntro`, and the demo screens.
5. Fill the `{{PLACEHOLDERS}}` in `docs/legal/` and `docs/launch/`, then publish the policies.
6. For each type you sync, add a `SyncRecord` struct and copy `supabase/migrations/20270101000100_items_sync.sql` with the table renamed.
7. Enable the App Group `group.<your bundle id>` on both App IDs in the developer portal. `tools/rename.py` rewrites the id in the entitlements and both Info.plist files. See `docs/patterns/widget.md`.

## What not to change without reason

These rules come from bugs found while building the template, so keep them:

- Local data is tagged with the owner account and never shown to, or pushed for, another account.
- The server refuses rows owned by another account and clamps client clocks to now plus 5 minutes.
- Deletes are tombstones, so an old device cannot bring a row back.
- Account deletion returns `deleted`, `not_deleted` or `unknown`. The app never guesses, and it keeps local data on `unknown`.
- Premium comes only from the RevenueCat entitlement, never from a stored flag.
- After cancelling a notification, NotifyKit re-reads the pending list to confirm it is gone.
- A widget reads only the App Group snapshot. It cannot see the app's database, network or state, so the app must publish after every change.
