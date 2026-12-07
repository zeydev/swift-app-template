# TelemetryKit

PostHog wrapper with consent and an event allowlist. Ported from Tempo `src/shared/lib/posthog.ts` and `src/shared/constants/posthog.ts`.

```swift
Telemetry.configure(apiKey: posthogKey, host: posthogHost)   // POSTHOG_API_KEY, POSTHOG_HOST
Telemetry.setConsent(storedChoice)                           // false until the user opts in
Telemetry.identify(userId: account.userId)                   // nil on sign-out resets the distinct id
Telemetry.capture(AppEvent.repCompleted(minutes: 25))
```

Defaults:

- Opted out until `setConsent(true)`. `capture` also no-ops without consent.
- Person profiles only for identified users. GeoIP enrichment off.
- No lifecycle events, no screen views, no autocapture, no session replay, no feature flag preload. Turning any of these on needs a privacy review and an update to the App Store privacy label.
- Events go only through the app's `TelemetryEvent` enum. Property values are `String`, `Int` or `Bool`. Do not put emails, free text or user-written content in properties.
- `identify(userId: nil)` calls `reset()` and re-applies the current consent.

Backend: when the app identifies a user, it must also record the distinct id in `posthog_identity_mappings(user_id, distinct_id)`. The `delete-account` function reads that table to purge the PostHog person before deleting the auth user (needs `POSTHOG_PERSONAL_API_KEY`, see `docs/setup/posthog.md`). This package does not write the mapping; the app or AccountKit does, after sign-in.

No unit tests: the logic is a thin pass-through to the SDK.

## Requested contract changes

- Define `TelemetryEvent` as a protocol (`name`, `properties: [String: TelemetryValue]`) that the app enum conforms to, instead of "an app-defined enum", so the package can compile without knowing the app's cases.
