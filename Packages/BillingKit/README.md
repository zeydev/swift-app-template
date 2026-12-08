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

Tests cover the pure rules, the eligibility mapping and the paywall plan (the test target links RevenueCat through BillingKit).

## PaywallPlan

`PaywallPlan` turns the loaded packages plus trial eligibility into rows a paywall can render. It is pure data: it does not import RevenueCat, does not call the store, and does not decide entitlement. `BillingService.isPremium` stays the only truth for access.

```swift
try await billing.loadOfferings()

let plan = PaywallPlan(packages: billing.packages)
// pass a fresher answer when you have one, for example after a restore
let samePlan = PaywallPlan(packages: billing.packages,
                           eligibility: ["$rc_annual": .ineligible])

plan.rows                   // ordered rows
plan.recommendedRow         // the single row marked recommended, if any
plan.isEmpty

if let row = plan.recommendedRow {
    try await billing.purchase(packageId: row.packageId)
}
```

Public API:

- `init(packages: [BillingPackage], eligibility: [String: TrialEligibility] = [:])`
- `rows: [PaywallPlan.Row]`, `recommendedRow: PaywallPlan.Row?`, `isEmpty: Bool`
- `PaywallPlan.Row`: `id`, `packageId`, `title`, `price`, `periodLabel`, `badge: String?`, `trialText: String?`, `eligibilityNote: String?`, `isRecommended: Bool`, `savingsPercent: Int?`, `savingsBasis: SavingsBasis?`, `period: Period`
- `PaywallPlan.Period`: `.annual`, `.monthly`, `.lifetime`, `.other`
- `PaywallPlan.SavingsBasis`: `.comparedToMonthly`, `.comparedToAnnual`

Behaviour:

- Rows are ordered annual, monthly, lifetime, then unrecognized periods. The period comes from the package and product identifiers, since the service exposes no period field. The offering's own order is kept inside a rank.
- The annual row is recommended when its eligibility is `.eligible`. Otherwise the cheapest per month wins, comparing the annual price divided by 12 with the monthly price. A lone row is recommended on its own.
- `trialText` is set only for `.eligible`. `.unknown` gets `eligibilityNote`, which promises nothing. `.ineligible` gets neither, so no state can read as a free trial it does not have.
- `price` is always the package's own `localizedPrice` string. Nothing is reformatted and no currency is hardcoded.
- `savingsPercent` is set only when two price strings parse to comparable numbers in the same currency: annual against monthly per month, and lifetime against one year of annual, and only when that is actually cheaper. `savingsBasis` says which comparison it is. Otherwise both are nil, so a view never shows a saving the strings cannot support.
- An `eligibility` entry overrides `package.trial` for that package id.
- Row titles and period labels are English defaults. Replace them with your own copy if the offering has better names.

## Requested contract changes

- Add `func loadOfferings() async throws`, `var packages: [BillingPackage]` and `var isConfigured: Bool` to the BillingKit interface. A paywall needs them and the contract lists none.
- `restore()` throws `BillingError.nothingToRestore` when it finds no premium purchase, so the UI can tell "restored" from "nothing found".
