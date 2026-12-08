# Data flow inventory

What the template collects out of the box. Add a row for every synced table, analytics event group, and vendor your app adds. Write the policy from this table, not the other way around.

"Delete-account" means the `delete-account` edge function. It purges the PostHog person (when `POSTHOG_PERSONAL_API_KEY` is set), asks Apple to revoke Sign in with Apple, then deletes the auth user. Tables that reference `auth.users ... on delete cascade` go with it.

| Data item | Stored in | Sent to | Purpose | Legal basis (EU/UK) | Retention | Deletion path |
|---|---|---|---|---|---|---|
| Email address | Supabase Auth | Resend (verification, reset), Apple (if Apple sign-in) | Account, sign-in, account email | Contract 6(1)(b) | While account exists | Delete-account |
| Password (hashed) | Supabase Auth | none | Email sign-in | Contract 6(1)(b) | While account exists | Delete-account |
| Supabase user id | Supabase Auth, every owned row, device | RevenueCat (app user id), PostHog (distinct id, after consent) | Owner key, subscription link, analytics id | Contract 6(1)(b); consent 6(1)(a) for PostHog | While account exists | Delete-account; PostHog purge; RevenueCat record not deleted automatically |
| Apple identifier, name (first sign-in only) | Supabase Auth, `profiles.display_name` | none | Apple sign-in, display name | Contract 6(1)(b) | While account exists | Delete-account plus Apple token revocation |
| Apple authorization code | not stored | Apple | Token revocation on delete | Contract 6(1)(b) | Single use | n/a |
| Synced content (`items` and your own tables) | Device (GRDB, tagged by owner), Supabase | none | Sync across devices | Contract 6(1)(b) | While account exists | Delete-account (cascade). Local copy cleared by the app on `deleted` |
| Deletion tombstones (`deleted_at`) | Device, Supabase | none | Stop an old device restoring a deleted row | Contract 6(1)(b) | While account exists | Delete-account (cascade) |
| Entitlement status, expiry, event ids | Supabase `user_entitlements` | from RevenueCat webhook | Premium across devices | Contract 6(1)(b), legal obligation 6(1)(c) | While account exists | Delete-account (cascade) |
| Purchase records | Apple, RevenueCat | RevenueCat to Supabase webhook | Billing | Contract 6(1)(b) | Per Apple and RevenueCat | Not deleted by the app. Request from RevenueCat on user request |
| Analytics events (`TelemetryEvent` cases), app and OS version, device type, session id | PostHog | PostHog | Product analytics | Consent 6(1)(a) | Set in PostHog project, state it in the policy | Consent off stops collection; delete-account purges person and events |
| Crash diagnostics (exception type, signal, termination reason) | Device (MetricKit) | PostHog, only after consent | Diagnose crashes | Consent 6(1)(a) | Set in PostHog project | Consent off drops it; delete-account purges person and events |
| Analytics consent flag | Device | none | Remember the choice | Legal obligation 6(1)(c) | Until changed or app removed | Uninstall |
| `posthog_identity_mappings` | Supabase | none | Only if an app uses a non-account distinct id | Consent 6(1)(a) | While account exists | Delete-account (cascade) |
| Feedback body, time, user id | Supabase `feedback` | none | Read and answer feedback | Legitimate interest 6(1)(f) | While account exists | Delete-account (cascade) |
| Account deletion operation id and outcome | Supabase `account_deletion_operations` | none | Idempotent retries | Legal obligation 6(1)(c) | Check the migration; state the period | Confirm whether it cascades; if kept, it must hold no personal data beyond the id |
| IP address, user agent, request path | Supabase logs | none | Operate and secure the API | Legitimate interest 6(1)(f) | Supabase plan log retention | Expires per Supabase |
| Verification and reset emails | Resend logs | Resend | Deliver auth email | Contract 6(1)(b) | Resend log retention | Expires per Resend |
| Unverified email accounts | Supabase Auth | none | Remove abandoned sign-ups | Legitimate interest 6(1)(f) | `PURGE_AFTER_DAYS` (default 7) | `purge-unverified-accounts` job |
| Local notification content | Device only | none | Reminders | Contract 6(1)(b) | Until fired or cancelled | NotifyKit cancel, uninstall |

## Things to check for your app

- Every new `TelemetryEvent` case: does it carry free text, email, or content? If so, remove the property.
- Every new synced table: does it `references auth.users on delete cascade`? If not, add it to `delete-account`.
- Every new vendor: add a row here and to `subprocessors.md`, then update the policy.
- Device-only data that survives account deletion (caches, recovery copies, install ids): disclose it.
