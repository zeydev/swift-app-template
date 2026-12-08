# AppConfigKit

Reads and validates the keys the app gets from `Info.plist`. The demo app used to do this inline, which meant the rules could only be checked by launching the app.

```swift
do {
    let config = try AppConfig.load()
} catch {
    fatalError("App configuration: \(error.localizedDescription)")
}
```

`AppConfig(values:requireProductionKeys:)` is the pure seam. Tests pass a dictionary and both flag values, so every rule runs on the simulator without a bundle or a build configuration.

## Rules

- `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `APP_URL_SCHEME` and `AppGroupID` are required. A missing key, a `$(` placeholder or a `your-` example value stops the launch with a readable message.
- `SUPABASE_URL` must be `https` and have a dotted host.
- `AppGroupID` must start with `group.` and contain a dot after it.
- `REVENUECAT_API_KEY`, `POSTHOG_API_KEY` and `POSTHOG_HOST` are optional. Empty or placeholder means "off", which is what the packages expect.
- `PRIVACY_POLICY_URL` and `TERMS_OF_SERVICE_URL` are optional. Empty hides the links in onboarding; a non-https value stops the launch.
- `APP_STORE_URL` is optional. Empty hides the share row in Settings; set it to the live App Store link.
- Release builds refuse a RevenueCat key that starts with `test_`, because it sells nothing while looking configured.
