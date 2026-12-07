# BillingKit

RevenueCat wrapper: one `premium` entitlement, identity tied to the Supabase user, and a serial queue so a sign-out cannot interleave with a purchase.

```swift
let billing = BillingService(apiKey: revenueCatKey)    // REVENUECAT_API_KEY
await billing.identify(userId: account.userId)         // on every auth change, nil on sign-out
try await billing.loadOfferings()                      // fills billing.packages for a paywall
try await billing.purchase(packageId: "$rc_annual")
try await billing.restore()                            // throws .nothingToRestore if no premium
billing.isPremium
```

Rules:

- `isPremium` comes only from the `premium` entitlement in RevenueCat `CustomerInfo`. Never store it or read it from a preference.
- `identify`, `loadOfferings`, `purchase` and `restore` run on one serial queue, so a sign-out cannot interleave with a purchase.
- Trial eligibility has three states. Show "free trial" copy only for `.eligible`. `.unknown` means RevenueCat could not answer. Show neutral copy then, never "free trial" and never "charged today".
- Release builds refuse keys that start with `test_`. `isConfigured` is then false and every call throws `.notConfigured`.
- The backend's copy of entitlements comes from the `revenuecat-webhook` function writing `user_entitlements`. See `docs/setup/revenuecat.md`.

Tests cover the pure rules and the eligibility mapping (the test target links RevenueCat through BillingKit).

## Requested contract changes

- Add `func loadOfferings() async throws`, `var packages: [BillingPackage]` and `var isConfigured: Bool` to the BillingKit interface. A paywall needs them and the contract lists none.
- `restore()` throws `BillingError.nothingToRestore` when it finds no premium purchase, so the UI can tell "restored" from "nothing found".
