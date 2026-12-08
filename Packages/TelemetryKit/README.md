# TelemetryKit

PostHog wrapper with consent and an event allowlist.

```swift
Telemetry.configure(apiKey: posthogKey, host: posthogHost)   // POSTHOG_API_KEY, POSTHOG_HOST
Telemetry.setConsent(storedChoice)                           // false until the user opts in
Telemetry.identify(userId: account.userId)                   // nil on sign-out resets the distinct id
Telemetry.capture(AppEvent.itemCreated)
```

Defaults:

- Opted out until `setConsent(true)`. `capture` also no-ops without consent.
- Person profiles only for identified users. GeoIP enrichment off.
- No lifecycle events, no screen views, no autocapture, no session replay, no feature flag preload. Turning any of these on needs a privacy review and an update to the App Store privacy label.
- Events go only through the app's `TelemetryEvent` enum. Property values are `String`, `Int` or `Bool`. Do not put emails, free text or user-written content in properties.
- `identify(userId: nil)` calls `reset()` and re-applies the current consent.

Backend: when the app identifies a user, it must also record the distinct id in `posthog_identity_mappings(user_id, distinct_id)`. The `delete-account` function reads that table to purge the PostHog person before deleting the auth user (needs `POSTHOG_PERSONAL_API_KEY`, see `docs/setup/posthog.md`). This package does not write the mapping; the app or AccountKit does, after sign-in.

No unit tests: the logic is a thin pass-through to the SDK.

## Crash reporting

`CrashReporter` subscribes to MetricKit and reports crashes as non-fatal errors through `Telemetry.capture(error:properties:)`, so the same consent gate applies.

```swift
Telemetry.configure(apiKey: posthogKey, host: posthogHost)
Telemetry.setConsent(storedChoice)
CrashReporter.start()      // once per launch, after configure
```

What it does:

- Registers an `MXMetricManager` subscriber and drains `MXMetricManager.shared.pastDiagnosticPayloads` at startup, so reports MetricKit already holds are processed.
- Reports only `MXCrashDiagnostic` entries: exception type, signal, and the first line of the termination reason. The call stack tree, VM region block and every other field stay on the device.
- Caps the work at 5 crashes per launch, counted across every payload that launch delivers. The rest are dropped, not queued.
- Never runs before `configure`. With consent off, `capture` no-ops and the payload is discarded.

Limits to know:

- The app that crashed cannot report its own crash. The first report after a crash always describes a previous run, usually on the next launch.
- Diagnostics can arrive minutes after launch, or on a later launch. MetricKit controls the delivery time.
- No MetricKit key is needed in `Info.plist`, and crash diagnostics need no background mode. Silent (`content-available`) pushes are the case that adds `UIBackgroundModes`.
- Sending crash data changes the App Store privacy answer: declare "Crash Data" under "Diagnostics" when the app reports it. Get that reviewed with the rest of the analytics choice.

## Requested contract changes

- Define `TelemetryEvent` as a protocol (`name`, `properties: [String: TelemetryValue]`) that the app enum conforms to, instead of "an app-defined enum", so the package can compile without knowing the app's cases.
