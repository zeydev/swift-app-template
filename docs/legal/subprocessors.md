# Subprocessors

Check each vendor's page before publishing. URLs and terms change. Save a dated copy of each signed or accepted DPA with your records.

| Vendor | Role | Receives | Region notes | DPA and privacy |
|---|---|---|---|---|
| Supabase | Processor: auth, Postgres database, edge functions, logs | Email, password hash, user id, Apple identifier and name, synced content, entitlements, feedback, request IP and metadata | You choose the project region at creation. It cannot be moved later without migration. Support and logging may happen elsewhere | DPA: https://supabase.com/legal/dpa (request a signable copy in the dashboard). Privacy: https://supabase.com/privacy. Subprocessors: https://supabase.com/legal/subprocessors |
| PostHog | Processor: product analytics, only after consent | Account user id as distinct id, allowlisted events, app and OS version, device type, session id, IP (turn off IP capture in project settings if you do not need it) | US Cloud or EU Cloud (Frankfurt). Pick at signup; set `POSTHOG_HOST` to match | DPA: https://posthog.com/dpa. Privacy: https://posthog.com/privacy |
| RevenueCat | Processor: subscription status, receipt validation, webhook | User id as app user id, purchase and entitlement data, device and OS information | US hosted | DPA: https://www.revenuecat.com/dpa. Privacy: https://www.revenuecat.com/privacy |
| Resend | Processor: sends Supabase Auth email over SMTP | Email address, email body with a time-limited link, delivery logs | US by default; check for other sending regions | DPA: https://resend.com/legal/dpa. Privacy: https://resend.com/legal/privacy-policy |
| Apple | Independent controller for Sign in with Apple, App Store purchases, push | Apple account data you share, purchase records, push tokens and payloads | Global | Apple Developer Program License Agreement covers app data; privacy: https://www.apple.com/legal/privacy/ |

## Notes

- Apple is not your processor. Describe it in the policy as an independent company under its own privacy policy.
- RevenueCat uses purchase data for its own dashboard analytics. Say so in the policy if your plan or settings allow it.
- If you add a vendor (crash reporting, feedback board, email marketing), add it here, to `data-flow-inventory.md`, and to the policy before release.
