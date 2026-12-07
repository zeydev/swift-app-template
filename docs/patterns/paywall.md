# Paywall pattern

Rules distilled from a production paywall and its copy model. They come from App Review rule 3.1.2 and from bugs where the copy promised a trial the user could not get.

## Trial copy depends on eligibility

Keep all paywall copy in one function of the trial eligibility, so the button, badge and fine print cannot disagree.

| Eligibility | Button | Badge | Fine print under the plan |
|---|---|---|---|
| `.eligible` | "Start 7-day free trial" | "7-day free trial" | "7-day free trial, then $39.99/year. Renews automatically. Cancel anytime in Apple settings." |
| `.ineligible` | "Continue to purchase" | none, or "Subscription plan" | "Billed today at $39.99/year. Renews automatically. Cancel anytime in Apple settings." |
| `.unknown` | "Continue to purchase" | none | "The App Store will show the final price and any free trial before you confirm." |

- Only a confirmed `.eligible` from BillingKit (`package.trial.mayShowFreeTrial`) may mention a trial, "free", or "no charge today". Treat a failed or missing answer as `.unknown`, never as eligible.
- BillingKit checks eligibility per package. One plan can have a trial while another does not. One plan can have a trial while another does not.
- If you show a trial timeline (today, reminder on day 5, billed on day 7), show it only for `.eligible`, and compute the dates from the store's trial length, not a constant.

## Price

- Show the localized StoreKit price that BillingKit exposes as `package.localizedPrice`. Never hard-code prices; a hard-coded price is wrong in every other storefront.
- While prices load, show "Loading App Store price..." and disable purchase. If loading fails, show "App Store price unavailable" and turn the button into "Retry price".
- State the billing period next to every price ("$39.99/year") and say it renews automatically on the purchase screen itself.
- A per-week or per-month breakdown of an annual price may appear only as secondary text beside the real billed amount.

## Required controls

- A "Restore purchases" button, with a busy state while it runs and a clear message for "nothing to restore".
- Terms of Use (EULA) and Privacy Policy links on the paywall, opening in-app or in Safari.
- A visible way to continue free or close. Never hide it, delay it, or make it low contrast.
- Disable the purchase button while purchasing, restoring, refreshing prices, or waiting for Ask to Buy approval, and label each state.

## What not to claim

- No "free" or "trial" wording without confirmed eligibility.
- No "cancel anytime" without saying where ("in Apple settings").
- No discount percentages against a price nobody ever charged.
- No feature the app does not have, and no premium gate on something that is free elsewhere in the app.
- No countdown timers or "offer ends" pressure unless an actual offer ends.
- Premium state comes only from the RevenueCat `premium` entitlement after the purchase returns. Never unlock from a local flag or an optimistic UI state.

## Measure

`paywall_viewed` with the source (`onboarding`, `settings`, `gate`), `paywall_plan_selected`, `paywall_purchase_started`, `paywall_purchase_result` (`purchased`, `cancelled`, `pending`, `failed`), `paywall_restore_result`, and `paywall_closed`. Send the plan id and eligibility bucket, never the price string.
