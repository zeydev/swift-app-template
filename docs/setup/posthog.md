# PostHog setup

TelemetryKit reads `POSTHOG_API_KEY` and `POSTHOG_HOST`. The `delete-account` function uses a personal API key to purge a user's person record.

## 1. Pick the region

PostHog runs separate US and EU clouds. Data cannot move between them later. Pick EU if most users are in the EU or you want EU data residency.

| Region | App ingest host (`POSTHOG_HOST`) | Dashboard and API host |
|---|---|---|
| US | `https://us.i.posthog.com` | `https://us.posthog.com` |
| EU | `https://eu.i.posthog.com` | `https://eu.posthog.com` |

## 2. Create the project

1. Sign up at the region you picked and create a project for this app.
2. Project settings, then General: copy the Project API key (starts with `phc_`) and the Project ID (a number).
3. In `App/Config.xcconfig`:

```
POSTHOG_API_KEY = phc_xxxxxxxx
POSTHOG_HOST = https:/$()/us.i.posthog.com
```

The project key is public by design. It can only send events.

## 3. Privacy settings

In Project settings:

1. Turn off Session replay recording (TelemetryKit also keeps it off in code).
2. Turn off Autocapture and heatmaps for web if shown; they do not apply to native but keep the project clean.
3. Turn on Discard client IP data. TelemetryKit already disables GeoIP lookup.
4. Set data retention to the shortest period you need.

## 4. Personal API key for deletion

1. Your avatar, then Settings, then Personal API keys, then Create.
2. Scope: this project only. Permissions: `person:write` (and `person:read`). Nothing else.
3. Copy the key (starts with `phx_`).
4. Set Supabase secrets:

```
supabase secrets set POSTHOG_PERSONAL_API_KEY=phx_xxxxxxxx
supabase secrets set POSTHOG_PROJECT_ID=12345
supabase secrets set POSTHOG_HOST=https://us.posthog.com
```

Note the function uses the dashboard host, not the `.i.` ingest host. This key can delete data. Never put it in the app.

## Verify

1. Run a debug build, grant analytics consent, trigger one event.
2. Activity in PostHog shows the event with only allowlisted properties and no `$geoip_*` properties.
3. Before consent, trigger the same event. Nothing arrives.
4. Sign in. The person shows the Supabase user id as distinct id. In Supabase, `posthog_identity_mappings` has a row for the user.
5. Delete a test account in the app. The person disappears from PostHog Persons.
