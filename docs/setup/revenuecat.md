# RevenueCat setup

BillingKit reads `REVENUECAT_API_KEY`. The entitlement must be named `premium`. The backend learns about purchases through the `revenuecat-webhook` function.

## 1. App Store Connect products

1. Sign the Paid Applications agreement under Business (Agreements, Tax, and Banking). Products do not load until it is active.
2. Open your app, then Monetization, then Subscriptions. Create a subscription group, for example `Premium`.
3. Add products, for example `premium_monthly` and `premium_annual`. Set duration, price, and at least one localization.
4. Optional: add an introductory offer (free trial) on a product. BillingKit shows "free trial" only when RevenueCat confirms the user is eligible.
5. Add a review screenshot for each product. Status must reach Ready to Submit.

## 2. In-App Purchase key

1. In App Store Connect: Users and Access, then Integrations, then In-App Purchase. Generate a key.
2. Download the `.p8` (once only) and note the Key ID and Issuer ID.
3. Older setups use an App-Specific Shared Secret (Monetization, then App-Specific Shared Secret). RevenueCat now prefers the In-App Purchase key. Use the secret only if RevenueCat asks for it.

## 3. RevenueCat project

1. At https://app.revenuecat.com create a project and add an App Store app with your bundle ID.
2. Upload the In-App Purchase key (`.p8`, Key ID, Issuer ID).
3. Products: import the App Store products.
4. Entitlements: create one with identifier `premium`. Attach every paid product.
5. Offerings: create an offering (for example `default`), mark it Current, and add packages (`$rc_monthly`, `$rc_annual`) pointing at the products.

## 4. Public SDK key

1. Project settings, then API keys. Copy the App Store public key (starts with `appl_`).
2. In `App/Config.xcconfig`:

```
REVENUECAT_API_KEY = appl_xxxxxxxx
```

Keys starting with `test_` are Test Store keys. Debug builds accept them. Release builds refuse them and BillingKit stays off.

## 5. Webhook to Supabase

1. Make a secret: `openssl rand -hex 32`.
2. Set it in Supabase: `supabase secrets set REVENUECAT_WEBHOOK_SECRET=<secret>`.
3. In RevenueCat: Integrations, then Webhooks, then Add.
   - URL: `https://<project-ref>.supabase.co/functions/v1/revenuecat-webhook`
   - Authorization header value: `Bearer <secret>` (match exactly what the function compares against)
   - Environment: both sandbox and production, or production only once you launch.
4. Save and click Send test event.
5. The webhook re-reads the subscriber from RevenueCat before it writes, so the latest state always wins. In RevenueCat, open Project settings, then API keys, and create a secret API key (v1, starts with `sk_`). Set it with `supabase secrets set REVENUECAT_SECRET_API_KEY=<sk_key>`. Never put this key in the app.

## 6. Sandbox testing

1. In App Store Connect: Users and Access, then Sandbox, create a sandbox tester.
2. On a device: Settings, then Developer (or App Store), then Sandbox Account, sign in.
3. Run a debug build, buy a package, and confirm `isPremium` turns true.
4. Test Restore on a fresh install.
5. Sandbox renewals are fast (a month lasts minutes), so you can watch expiry.

## Verify

1. RevenueCat Customers shows the sandbox purchase under the Supabase user id (not an anonymous `$RCAnonymousID`).
2. The entitlement `premium` is active on that customer.
3. In Supabase, `select * from user_entitlements_active;` shows a row for the user.
4. RevenueCat webhook log shows 200 responses.
