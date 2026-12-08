# Supabase setup

Supabase holds auth, the synced tables and the edge functions (`delete-account`, `revenuecat-webhook`).

## 1. Create the project

1. Go to https://supabase.com/dashboard and click New project.
2. Pick a region near your users. Save the database password in a password manager.
3. Wait for the project to finish provisioning.

## 2. Copy the URL and anon key into the app

1. Open Project Settings, then API (labelled API Keys on newer dashboards).
2. Copy the Project URL and the anon (publishable) key.
3. In `App/Config.xcconfig` (copy it from `Config.example.xcconfig`; it is git-ignored):

```
SUPABASE_URL = https:/$()/<project-ref>.supabase.co
SUPABASE_ANON_KEY = <anon key>
APP_URL_SCHEME = myapp
```

The `$()` stops xcconfig from reading `//` as a comment. Never put the service role key in the app.

## 3. Auth URLs

1. Open Authentication, then URL Configuration.
2. Set Site URL to `myapp://auth/callback` (use your `APP_URL_SCHEME`).
3. Add these Redirect URLs:
   - `myapp://auth/callback`
   - `myapp://reset-password`
4. Under Authentication, then Providers, then Email: keep Confirm email on. Set up custom SMTP first (see `resend.md`), because the built-in sender has a very low hourly limit.
5. Under Authentication, then Providers: turn off Anonymous sign-ins unless your app uses them. The sync tables refuse anonymous users.

## 4. Sign in with Apple

1. Finish `apple.md` steps 1 and 2 first.
2. Open Authentication, then Providers, then Apple, and enable it.
3. Client IDs: enter your app's bundle ID (for example `com.example.myapp`). Native sign-in sends an ID token whose audience is the bundle ID.
4. The secret key field is needed only for web OAuth. Native iOS sign-in does not need it.

## 5. Deploy migrations and functions

Install the Supabase CLI, then from the repo root:

```
supabase login
supabase link --project-ref <project-ref>
supabase db push
supabase functions deploy delete-account
supabase functions deploy revenuecat-webhook --no-verify-jwt
```

`revenuecat-webhook` is called by RevenueCat, not by a signed-in user, so it checks its own Authorization secret instead of a JWT.

## 6. Function secrets

Set these with `supabase secrets set NAME=value` (or Edge Functions, then Secrets in the dashboard). `SUPABASE_URL`, `SUPABASE_ANON_KEY` and `SUPABASE_SERVICE_ROLE_KEY` are injected automatically.

| Secret | Used by | Where it comes from |
|---|---|---|
| `REVENUECAT_WEBHOOK_SECRET` | revenuecat-webhook | A long random string you make. Also pasted into RevenueCat (`revenuecat.md`). |
| `POSTHOG_PERSONAL_API_KEY` | delete-account | PostHog personal API key (`posthog.md`). Optional. Without it, deletion skips the PostHog purge. |
| `POSTHOG_PROJECT_ID` | delete-account | PostHog project ID (`posthog.md`). |
| `POSTHOG_HOST` | delete-account | `https://us.posthog.com` or `https://eu.posthog.com` (the app host, not the ingest host). |
| `APPLE_TEAM_ID` | delete-account | `apple.md` step 3. |
| `APPLE_KEY_ID` | delete-account | `apple.md` step 3. |
| `APPLE_PRIVATE_KEY` | delete-account | Contents of the `.p8` file, including the BEGIN and END lines. |
| `APPLE_CLIENT_ID` | delete-account | Your bundle ID. |
| `DELETION_BUCKETS` | delete-account | Optional. Comma-separated storage buckets to empty under `<userId>/` when an account is deleted. Unset means the app has no storage. |
| `REVENUECAT_SECRET_API_KEY` | revenuecat-webhook | RevenueCat secret API key (v1, starts with `sk_`). The webhook re-reads the subscriber with it so the latest state always wins. |
| `CRON_SECRET` | purge-unverified-accounts | A long random string you make. Sent by the pg_cron job in a header (see `supabase/README.md`). |
| `PURGE_AFTER_DAYS` | purge-unverified-accounts | Optional. Days before an unconfirmed account is deleted. Default 7. |
| `DELETION_LOG_RETENTION_DAYS` | purge-unverified-accounts | Optional. Days to keep `account_deletion_operations` rows. Default 30. |

Make a random secret with `openssl rand -hex 32`.

## 7. Scheduled purge (pg_cron)

1. Open Database, then Extensions, and enable `pg_cron`.
2. If a migration ships a purge job (for example removing tombstones older than 90 days or finished deletion operations), check it is listed:

```sql
select jobname, schedule, active from cron.job;
```

3. If it is missing, run the `cron.schedule(...)` call from that migration in the SQL editor.

## 8. Storage (optional)

The template ships no bucket, so nothing has to be configured. When you add one:

1. Create a private bucket. Public buckets are permanent public URLs, not signed links.
2. Store every object under the account id, `"<userId>/<file>"`. Account deletion removes storage objects under that prefix.
3. Set `DELETION_BUCKETS` to the bucket names, comma separated, so `delete-account` empties the prefix after the auth user is deleted. Without it, files outlive the account while the function still reports `deleted`.
4. Add a policy on `storage.objects` that pins the first path segment to the caller:

```sql
create policy "owners read their files" on storage.objects for select to authenticated
  using (bucket_id = 'your-bucket' and (storage.foldername(name))[1] = (select auth.uid())::text);
```

Add matching insert/update/delete policies. The service role bypasses them, which is how `delete-account` purges.

## Verify

1. In the SQL editor, run `select tablename, rowsecurity from pg_tables where schemaname = 'public';`. Every table shows `rowsecurity = true`.
2. Run the app in the simulator, sign up with a real email, tap the confirmation link, and check the app opens signed in.
3. Under Authentication, then Users, the new user is listed.
4. Under Edge Functions, every function you deployed shows as deployed.
