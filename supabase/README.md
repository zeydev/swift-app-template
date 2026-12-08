# Supabase backend

App-agnostic backend for the template: auth profiles, one example LWW sync table, RevenueCat entitlements, analytics mapping, feedback, and three edge functions.

## Migrations

| File | What it does |
|---|---|
| `20270101000000_profiles.sql` | `profiles` table, trigger that creates a row on `auth.users` insert, owner select/update RLS (non-anonymous), `touch_updated_at()` trigger. Clients can update `display_name` only. |
| `20270101000100_items_sync.sql` | Example sync table `items` and RPC `upsert_items_lww(rows jsonb)`: LWW on `client_updated_at`, clocks clamped to `now() + 5 min`, cross-account rows refused (42501), tombstone deletes, deterministic tie-break. Copy this file and rename `items` to add a synced table. |
| `20270101000200_entitlements.sql` | `user_entitlements` (service role writes only, owner reads), `revenuecat_snapshot_order_seq`, RPCs `reserve_revenuecat_snapshot_order()` and `record_revenuecat_entitlement_snapshot(...)`, and the `security_invoker` view `user_entitlements_active` where `expires_at` decides `is_active`. |
| `20270101000300_analytics_feedback_deletion.sql` | `posthog_identity_mappings` (client upsert own, service role reads), `feedback` (insert own, nonblank body), `account_deletion_operations` (idempotency for `delete-account`, service role only). |
| `20270101000400_revoke_anon.sql` | Revokes every table, sequence and function grant from `anon`, now and by default for future objects. |

Test: `supabase test db` runs `tests/upsert_items_lww.test.sql` (newer wins, older loses, clamp, cross-account refused, tombstone, isolation).

## Functions

| Function | What it does | Secrets (names only) |
|---|---|---|
| `delete-account` | POST with the user's JWT, body `{"operationId","appleAuthorizationCode"?}`. Purges the PostHog person if configured, revokes the Apple token (best effort, never blocks), deletes the auth user, then removes storage objects under `<userId>/` in the configured buckets (best effort). Returns `deleted`, `not_deleted` or `unknown`. Same `operationId` returns the same outcome. | `POSTHOG_PERSONAL_API_KEY`, `POSTHOG_PROJECT_ID`, `POSTHOG_HOST` (optional, default `https://us.posthog.com`), `APPLE_TEAM_ID`, `APPLE_KEY_ID`, `APPLE_PRIVATE_KEY`, `APPLE_CLIENT_ID`, `DELETION_BUCKETS` (optional, comma-separated) |
| `revenuecat-webhook` | Checks the `Authorization` header, reserves a snapshot order, reads current subscriber state from RevenueCat, writes `user_entitlements` only if newer. Ignores sandbox and non-UUID app user ids. | `REVENUECAT_WEBHOOK_SECRET`, `REVENUECAT_SECRET_API_KEY` |
| `purge-unverified-accounts` | Deletes email-only accounts not confirmed after N days. Header `x-cron-secret`. Body `{"dryRun":true}` only counts. Prunes old deletion-log rows on each run. | `CRON_SECRET`, `PURGE_AFTER_DAYS` (optional, default 7), `DELETION_LOG_RETENTION_DAYS` (optional, default 30) |

`SUPABASE_URL` and `SUPABASE_SERVICE_ROLE_KEY` are injected by the platform. `verify_jwt` per function is set in `config.toml`.

## Deploy

```sh
supabase link --project-ref <ref>
supabase db push
supabase functions deploy delete-account
supabase functions deploy revenuecat-webhook
supabase functions deploy purge-unverified-accounts
supabase secrets set REVENUECAT_WEBHOOK_SECRET=... REVENUECAT_SECRET_API_KEY=... CRON_SECRET=...
supabase secrets set POSTHOG_PERSONAL_API_KEY=... POSTHOG_PROJECT_ID=...
supabase secrets set APPLE_TEAM_ID=... APPLE_KEY_ID=... APPLE_CLIENT_ID=... APPLE_PRIVATE_KEY="$(cat AuthKey_XXXX.p8)"
```

In RevenueCat, set the webhook URL to `https://<ref>.supabase.co/functions/v1/revenuecat-webhook` and the Authorization header to the same value as `REVENUECAT_WEBHOOK_SECRET`.

Deploy with the CLI, not the dashboard. `config.toml` turns JWT verification off for `revenuecat-webhook` and `purge-unverified-accounts`, and only `supabase functions deploy` applies that setting. A dashboard deploy leaves verification on, so RevenueCat gets 401s and the cron job gets 401s, and the only symptom is missing entitlements and a growing pile of unverified accounts.

Edit `config.toml` redirect URLs to your `APP_URL_SCHEME`, then push auth config with `supabase config push`.

## Purge schedule

Run daily with `pg_cron` + `pg_net` (enable both extensions in the dashboard). Store the secret in Vault rather than in SQL:

```sql
select vault.create_secret('<CRON_SECRET value>', 'cron_secret');

select cron.schedule('purge-unverified-accounts', '0 4 * * *', $$
  select net.http_post(
    url := 'https://<ref>.supabase.co/functions/v1/purge-unverified-accounts',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-cron-secret', (select decrypted_secret from vault.decrypted_secrets where name = 'cron_secret')
    ),
    body := '{}'::jsonb
  );
$$);
```

Try `{"dryRun": true}` once by hand before scheduling.
