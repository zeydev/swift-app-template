# Agent workflow

Use this for issues, PRs, merges, and large product ideas.

## Issue to draft PR

Before editing:

- Run `git switch main`, `git pull`, and `git status`.
- If the tree has modified, staged, or untracked files, stop and report them. Ask whether to commit, stash, ignore, or keep them.
- Read the issue, its acceptance criteria, non-goals, linked spec, and the files involved.
- Check open PRs and branches for overlapping work on shared packages, the schema, or `CONTRACT.md`.
- Create a branch: `<agent>/<ISSUE-ID>-short-title`, for example `claude/APP-12-reset-password-link`.
- Move the issue to In Progress.

While editing:

- Implement only the acceptance criteria. No opportunistic refactors and no unrelated files.
- Follow the existing style and the package boundaries in `CONTRACT.md`. Prefer existing helpers over new abstractions.
- Preserve existing behavior unless the issue changes it.
- Put pure logic in a package so it can be unit tested.
- Add or update tests when logic, data flow, persistence, or user-visible behavior changes.
- Check `docs/LESSONS.md` for the area you touch. Run `docs/SECURITY.md` checks if you touch auth, the schema, edge functions, billing, or deep links.

Before the PR:

- Run the narrowest useful check, then the full suite for structural changes:
  - Package tests: `swift test --package-path Packages/<Name>` (on a Mac).
  - App tests: `xcodebuild test -scheme <AppScheme> -destination 'platform=iOS Simulator,name=<Device>'`
  - Backend: `supabase test db` for pgTAP, and `deno check` on changed functions.
- If a broad check fails for unrelated reasons, say so in the PR and list the targeted checks that passed.
- Review the diff for unrelated changes.
- Open a draft PR. Title: `type(scope): description (ISSUE-ID)`.
- Fill in `.github/pull_request_template.md`, including concrete How To Test steps the owner can run on a simulator or device.
- Call out changes to `CONTRACT.md`, the schema, shared packages, or stored data shape in the Risk section.

After the PR:

- Move the issue to In Review.
- Merge only after checks pass, the owner verifies behavior and approves this PR by name, and GitHub reports no conflicts.
- Move the issue to Done after merge. Then `git switch main`, `git pull`, and delete the merged branch.
- App Store submission, device checks, and legal steps stay with the owner.

## Big ideas

For a large or vague idea, do not code yet. Split it into issues, each with:

- problem and why
- acceptance criteria
- non-goals
- risks
- suggested order
- How To Test steps

Wait for owner approval before implementing.

## Review standard

Review a PR against its issue only. Look for acceptance gaps, bugs, broken data flow, scope creep, security issues, missing loading and error states, accessibility gaps, and code that will be hard for the next agent to change. Skip unrelated suggestions unless they are severe.

Group feedback as:

1. Must fix before merge
2. Should fix soon
3. Safe to merge

Re-verify every finding against the code before reporting it.
