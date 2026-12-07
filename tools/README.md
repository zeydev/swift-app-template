# Tools

## rename.py

Renames the template for a new app. It rewrites the product name, the app and widget bundle ids, the App Group id, the URL scheme and the display name in every text file, then checks that no template value survives.

```sh
python3 tools/rename.py --name Tempo --bundle-id com.zey.tempo --dry-run
python3 tools/rename.py --name Tempo --bundle-id com.zey.tempo --display-name "Tempo Focus" --scheme tempo
```

- It refuses to run on a dirty working tree unless you pass `--force`, so a bad rename is one `git checkout .` away from undone.
- `--dry-run` prints every file it would touch and writes nothing.
- The widget bundle id keeps its `.widget` suffix, and the App Group becomes `group.<bundle id>`.
- After it runs, regenerate the project with `xcodegen` and register the new App Group on both App IDs in the developer portal.

## asc.py

A small App Store Connect API client. It signs an ES256 JWT with your API key and sends one request. It prints `HTTP <status>` on the first line and the JSON body after it.

### Setup

1. App Store Connect, Users and Access, Integrations, App Store Connect API: create a key with the narrowest role that does the job (App Manager for metadata). Download the `.p8` once.
2. Put the key and a config file outside the repo:

```json
{
  "key_id": "{{ASC_KEY_ID}}",
  "issuer_id": "{{ASC_ISSUER_ID}}",
  "private_key_path": "~/.asc/AuthKey_{{ASC_KEY_ID}}.p8"
}
```

Default path is `~/.asc/config.json`. Set `ASC_CONFIG` to use another file. `ASC_KEY_ID`, `ASC_ISSUER_ID` and `ASC_PRIVATE_KEY_PATH` override single fields.

3. `pip install cryptography`

### Examples

```sh
# Read the app record
python3 tools/asc.py GET /v1/apps/{{ASC_APP_ID}}

# List versions and their states
python3 tools/asc.py GET "/v1/apps/{{ASC_APP_ID}}/appStoreVersions?fields[appStoreVersions]=versionString,appStoreState"

# List builds, newest first
python3 tools/asc.py GET "/v1/builds?filter[app]={{ASC_APP_ID}}&sort=-uploadedDate&limit=5"

# Subscription groups and products
python3 tools/asc.py GET /v1/apps/{{ASC_APP_ID}}/subscriptionGroups
python3 tools/asc.py GET /v1/subscriptionGroups/{{GROUP_ID}}/subscriptions

# Update a localization (body on stdin), then read it back
python3 tools/asc.py PATCH /v1/appStoreVersionLocalizations/{{LOCALIZATION_ID}} < payload.json
python3 tools/asc.py GET /v1/appStoreVersionLocalizations/{{LOCALIZATION_ID}}
```

PowerShell: `Get-Content -Raw payload.json | py -3 tools/asc.py PATCH /v1/...`

### Rules

- Read the current value before any write.
- Make only writes you are authorized to make. Submitting for review and releasing stay manual.
- After every write, GET the changed resource and check the stored values. A 200 on PATCH is not proof.
- The script never prints the token. Do not paste the config or `.p8` into chats, logs or the repo.

## Not included

`asc_subscription_review_screenshots.py` from the reference app was left out. It hardcodes one app's subscription ids and log paths and depends on Pillow. Uploading a review screenshot is a one-time click per product in App Store Connect; write a script only if you ship many products or locales.
