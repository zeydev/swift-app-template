# Agent instructions

These instructions apply to apps built from this template. Keep `AGENTS.md` and `CLAUDE.md` identical. An edit to one must be copied exactly to the other.

## Stack

Pure SwiftUI iOS app, iOS 17+, Swift 5.10 tools. Supabase backend, RevenueCat, PostHog. Read `README.md` and `CONTRACT.md` before changing anything shared.

## Package map

| Path | Owns |
|---|---|
| `App/` | App target, screens, wiring of packages, config |
| `Packages/DesignKit` | `Theme`, `Motion`, button styles, haptics, `LaunchIntro`, `SlidingTabShell` |
| `Packages/AccountKit` | Supabase client, email and Apple sign in, deep links, account deletion |
| `Packages/DataKit` | Local GRDB store tagged by owner, last-write-wins sync |
| `Packages/BillingKit` | RevenueCat, `premium` entitlement |
| `Packages/TelemetryKit` | PostHog, consent gate, app event enum |
| `Packages/NotifyKit` | Local notifications with confirmed cancellation |
| `supabase/` | Migrations, edge functions, pgTAP tests |
| `docs/setup/` | Online service setup and launch checklist |

## Contract rule

`CONTRACT.md` fixes the interfaces packages share. Do not change it as a side effect. If a change is needed, say so and record it under "Accepted changes" with the reason.

## Do not change without reason

- Local data is tagged with the owner account and never shown to, or pushed for, another account.
- The server refuses rows owned by another account and clamps client clocks to now plus 5 minutes.
- Deletes are tombstones, so an old device cannot bring a row back.
- Account deletion returns `deleted`, `not_deleted` or `unknown`. The app never guesses, and it keeps local data on `unknown`.
- Premium comes only from the RevenueCat entitlement, never from a stored flag.
- After cancelling a notification, NotifyKit re-reads the pending list to confirm it is gone.

## Commands

Replace the placeholders when you create the Xcode project.

- Build and run: open `<App>.xcodeproj` in Xcode, scheme `<AppScheme>`.
- App tests: `xcodebuild test -scheme <AppScheme> -destination 'platform=iOS Simulator,name=<Device>'`
- Package tests: `swift test --package-path Packages/<Name>`
- Backend tests: `supabase test db`
- Local backend: `supabase start`

## Rules

- Keep UI in `App/`. Put pure logic in a package so it can be tested.
- Use `Theme` colors and fonts and `Motion` animations. Respect Reduce Motion, Dynamic Type, and VoiceOver.
- Use native SwiftUI and iOS features before building custom ones.
- Never put secrets in the app. Only public keys go in `Config.xcconfig`, which is git-ignored.
- Mark unverified API usage with `// VERIFY:` and deliberate shortcuts with `// ponytail:`.
- Add tests when logic, data flow, persistence, or user-visible behavior changes.

## Docs

- `docs/LESSONS.md`: engineering rules from past bugs. Check the area you touch.
- `docs/SECURITY.md`: pre-launch security checklist and audit prompt.
- `docs/workflow/agent-workflow.md`: issue to draft PR process. Read it before any issue, PR, or merge.
- `.github/pull_request_template.md`: every PR follows it.
- `.claude/agents/`: `ui-reviewer` for UI changes, `test-writer` for package logic.

## Workflow

- Start from clean, updated `main`. Branch as `<agent>/<ISSUE-ID>-short-title`.
- Implement only the acceptance criteria.
- Open PRs as drafts. Merge only when the owner approves that PR.
