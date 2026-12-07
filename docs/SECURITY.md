# Security

Run this checklist before the first App Store submission and again before any release that changes the backend, auth, billing, or deep links. Then run the audit prompt at the end of this file against the whole repository.

## Pre-launch checklist

### Database (Supabase)

- [ ] RLS is enabled on every table in `public`, including tables added in the SQL editor. Check with `select relname from pg_class c join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public' and c.relkind = 'r' and not c.relrowsecurity;` (expect no rows).
- [ ] Every RLS table has policies. Owner policies use `auth.uid()`, never `user_metadata`.
- [ ] Insert and update policies have `with check`, so a user cannot write or move a row to another `user_id`.
- [ ] Policies refuse anonymous users (`(auth.jwt()->>'is_anonymous')::boolean is not true`) where the contract says non-anonymous only.
- [ ] `revoke all on <table> from anon` for every table, view, and function the app does not serve to signed-out users.
- [ ] Sync writes go only through `upsert_items_lww` style RPCs that take `user_id` from `auth.uid()`, never from the payload.
- [ ] Functions are `security invoker`. Any `security definer` function has `set search_path = ''`, checks the caller, and has `execute` revoked from `public` and `anon`.
- [ ] Views over user data use `security_invoker = true`.
- [ ] Storage buckets, if any, are private with owner policies.
- [ ] The pgTAP test in `supabase/` passes, and Supabase security advisors report no errors.

### Keys and secrets

- [ ] The app contains only the Supabase URL, the anon key, the RevenueCat public SDK key, and the PostHog project key. All other keys are server-side.
- [ ] The service role key exists only in edge function secrets. Search the repo for `service_role` and `SUPABASE_SERVICE_ROLE_KEY` outside `supabase/functions`.
- [ ] `Config.xcconfig` is git-ignored and was never committed. Check history with `git log --all -- App/Config.xcconfig`.
- [ ] No secret strings in source: search for `sk_`, `eyJ`, `Bearer `, `ghp_`, `AKIA`, `xox`, and long quoted random strings.
- [ ] Release builds refuse a RevenueCat key that starts with `test_`.
- [ ] Rotate any secret that was ever pasted into a chat, an issue, a log, or a commit.

### Edge functions

- [ ] Every function either verifies the user JWT (`supabase.auth.getUser(jwt)`) or checks a shared secret. None trust a user id from the request body.
- [ ] Webhook and cron secrets are compared in constant time (`_shared/http.ts` `secretMatches`), and a missing secret fails closed.
- [ ] Webhooks re-read the source of truth (for example the RevenueCat subscriber) instead of trusting the event body for entitlement state.
- [ ] Input is validated (UUID format, body size, allowed values) before any database call.
- [ ] Error responses return a short code or message, never stack traces, SQL errors, or env var names.
- [ ] Only `POST` changes state. Other methods return 405.

### Rate limits and abuse

- [ ] Supabase Auth rate limits are set for sign up, sign in, OTP, and password reset (dashboard: Auth, Rate Limits).
- [ ] Custom SMTP (Resend) has a sending limit, and email confirmation is on.
- [ ] Any edge function that calls a paid API or sends email has a per-user limit.
- [ ] Unverified accounts are purged on a schedule (`purge-unverified-accounts`).

### Auth and sessions

- [ ] The session lives in the Keychain (supabase-swift default). Never copy tokens to `UserDefaults`, files, or logs.
- [ ] Auth uses PKCE. Apple sign in sends a hashed nonce.
- [ ] Unused auth providers are disabled in the dashboard.
- [ ] Redirect URLs in Supabase list only `<scheme>://auth/callback` and `<scheme>://reset-password`.
- [ ] Account deletion revokes the Apple token, purges analytics, and deletes the auth user (App Store rule 5.1.1(v)).

### Deep links

- [ ] `handleOpenURL` accepts only the known hosts and paths, and ignores anything else.
- [ ] Link parameters are parsed with `URLComponents` and validated. A link never triggers a destructive action without user confirmation.
- [ ] A password reset link only changes the password of the session it created.
- [ ] Consider Universal Links for auth callbacks. Custom schemes can be claimed by another app.

### Logging and privacy

- [ ] Logs use `Logger` with `privacy: .private` for user data. No tokens, emails, or payloads in `print`.
- [ ] Error messages shown to users are mapped, not raw server text.
- [ ] Analytics events come only from the app's `TelemetryEvent` enum, with no free text, and only after consent.
- [ ] The privacy manifest (`PrivacyInfo.xcprivacy`) and App Store privacy labels match what the app and SDKs collect.

### Dependencies

- [ ] `Package.resolved` is committed. Each package comes from its official repository.
- [ ] Remove packages that nothing imports.
- [ ] Check release notes of supabase-swift, purchases-ios, posthog-ios, and GRDB for security fixes before release.

## Audit prompt

Paste this into a new agent session at the repository root.

```text
<role>
You are a senior application security engineer auditing an iOS app built mostly with AI coding tools. Stack: SwiftUI app with local Swift packages, Supabase (Postgres with RLS, Auth, Edge Functions in Deno/TypeScript), RevenueCat, PostHog. AI-generated code often ships with missing server-side checks, open database policies, hardcoded secrets, and trust in client-sent identity. Find every such gap.
</role>

<method>
Pass 1, discovery: read the whole repository before reporting. Map the app target, each package, every migration, every edge function, the config files, and every entry point: deep links, edge functions, webhooks, cron jobs, RPCs, and tables reachable with the anon key.
Pass 2, audit: work through every checklist item below. Give each item its own verdict:
PASS (cite file:line), FAIL (full finding), PARTIAL (say what is missing), or N/A (say why).
Do not group items. Do not skip items. Read files, do not guess. If something can only be checked in a dashboard, mark it NEEDS DASHBOARD CHECK and say exactly what to look at.
</method>

<finding_format>
For each FAIL:
FINDING #n
Severity: CRITICAL / HIGH / MEDIUM / LOW
Category: e.g. Missing RLS, Secret exposure
Location: path:line
CWE: CWE-xxx
What is wrong: plain description
Why it matters: what an attacker can do
Vulnerable code: exact snippet
Fix: corrected snippet, ready to paste
Effort: about x minutes
</finding_format>

<checklist>
1. Secrets
1.1 Hardcoded secrets in Swift, xcconfig, plist, scripts, TypeScript, SQL (sk_, eyJ, Bearer, ghp_, AKIA, xox, long random strings).
1.2 Config.xcconfig and .env files are git-ignored and absent from git history.
1.3 Only public keys ship in the app bundle. No service role key, webhook secret, or secret API key in the app target or packages.
1.4 Logs and user-facing errors never print tokens, keys, emails, or payloads.
1.5 The app fails fast in debug and degrades safely in release when a required config key is missing.

2. Database
2.1 RLS enabled on every public table.
2.2 Every RLS table has policies for the operations the app uses.
2.3 Insert and update policies have WITH CHECK on user_id.
2.4 Policies use auth.uid(), not user_metadata.
2.5 anon privileges revoked on tables, views, sequences, and functions not meant for signed-out users.
2.6 SECURITY DEFINER functions set search_path, check the caller, and revoke execute from public and anon.
2.7 Views over user data are security_invoker.
2.8 RPCs take identity from auth.uid(), never from parameters. Sync RPCs refuse rows owned by another user and clamp client clocks.
2.9 Dynamic SQL uses format() with %I/%L or parameters, never string concatenation.
2.10 Storage buckets are private with owner policies.

3. Auth and sessions
3.1 Session stored in the Keychain, not UserDefaults or files.
3.2 PKCE flow, and a hashed nonce for Sign in with Apple.
3.3 Edge functions verify the JWT with auth.getUser, not by decoding it locally.
3.4 Auth callback and password reset links are validated and bound to the right session.
3.5 Sign out clears local user data, queued writes, notifications, and analytics identity.
3.6 Account deletion is idempotent, revokes the Apple token, purges analytics, and never reports success it cannot confirm.

4. Server-side validation
4.1 Every edge function validates its input (types, UUIDs, sizes, enums).
4.2 Identity for writes comes from the verified JWT, never the request body.
4.3 State changes require POST.
4.4 Error responses do not leak stack traces, SQL, or env names.
4.5 Webhooks authenticate with a secret compared in constant time and fail closed when the secret is unset.
4.6 Entitlements are derived from the store, never from client claims or a stored client flag.

5. Client
5.1 Deep link handlers accept only known hosts and paths and validate every parameter.
5.2 No destructive action runs from a link without user confirmation.
5.3 WebViews, if any, do not load untrusted URLs with JavaScript bridges enabled.
5.4 Sensitive data is not written to logs, pasteboard, or unprotected files. File protection is set for local databases.
5.5 Info.plist requests only permissions the app uses.

6. Dependencies
6.1 Package.resolved and Deno imports are pinned.
6.2 Every package is the official one, with no suspicious or hallucinated names.
6.3 No unused dependencies.
6.4 No known CVEs in pinned versions.

7. Rate limits and abuse
7.1 Auth rate limits configured (NEEDS DASHBOARD CHECK if not in config).
7.2 Functions that send email or call paid APIs are rate limited per user.
7.3 Unverified accounts are cleaned up.

8. Privacy
8.1 Analytics sends nothing before consent and only allowlisted events with no free text.
8.2 Privacy manifest and App Store labels match actual collection.
8.3 Account deletion removes server data and third-party analytics data.
</checklist>

<report>
End with:
1. Posture rating from 1 to 10 with one line of reasoning.
2. Critical and high findings, ordered by severity.
3. Quick wins under 10 minutes.
4. A remediation order.
5. What is already done right.
6. A table of every checklist item and its verdict.
No app is ever fully secure. Report what you checked and what you could not.
</report>
```

Re-verify each finding against the code before fixing it. Earlier audits of this stack produced findings that were already fixed.
