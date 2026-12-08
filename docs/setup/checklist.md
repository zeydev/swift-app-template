# Launch checklist

Do these in order. Each step links to the detailed guide.

## Accounts and identifiers

1. [ ] Apple Developer account active, Paid Applications agreement signed. ([apple.md](apple.md), [revenuecat.md](revenuecat.md) step 1)
2. [ ] App ID registered with Sign in with Apple, and the App Group enabled on both the app and widget App IDs. URL scheme added in Xcode. ([apple.md](apple.md) steps 1 and 2)
3. [ ] App record created in App Store Connect with the same bundle ID.

## Backend

4. [ ] Supabase project created. URL and anon key in `Config.xcconfig`. ([supabase.md](supabase.md) steps 1 and 2)
5. [ ] Resend domain verified and custom SMTP set in Supabase. Templates edited. ([resend.md](resend.md))
6. [ ] Supabase redirect URLs set. Apple provider enabled. ([supabase.md](supabase.md) steps 3 and 4)
7. [ ] Migrations pushed and both functions deployed. ([supabase.md](supabase.md) step 5)
8. [ ] Apple revocation key created and its secrets set. ([apple.md](apple.md) step 3)

## Billing

9. [ ] Subscription group and products in App Store Connect. ([revenuecat.md](revenuecat.md) step 1)
10. [ ] RevenueCat project, `premium` entitlement, current offering. ([revenuecat.md](revenuecat.md) steps 2 and 3)
11. [ ] `appl_` key in `Config.xcconfig`. No `test_` key in release. ([revenuecat.md](revenuecat.md) step 4)
12. [ ] Webhook pointing at `revenuecat-webhook`, secret set on both sides. ([revenuecat.md](revenuecat.md) step 5)

## Analytics

13. [ ] PostHog project in the right region. Key and host in `Config.xcconfig`. ([posthog.md](posthog.md) steps 1 to 3)
14. [ ] Personal API key, project ID and host set as Supabase secrets. ([posthog.md](posthog.md) step 4)

## End-to-end checks

15. [ ] Email sign-up, confirm link, sign-in, password reset all work on a device.
16. [ ] Sign in with Apple works on a device.
17. [ ] Sandbox purchase sets `isPremium`, restore works on a fresh install, `user_entitlements_active` has a row.
18. [ ] No analytics events before consent. Events after consent carry only allowlisted properties.
19. [ ] Delete account: auth user gone, synced rows gone, PostHog person gone, Apple app link revoked.
20. [ ] Run every Verify section in the guides above.

## Store submission

21. [ ] Privacy nutrition label filled in and `PrivacyInfo.xcprivacy` present. ([apple.md](apple.md) step 5)
22. [ ] In-app account deletion is easy to find. ([apple.md](apple.md) step 4)
23. [ ] Subscription products attached to the first app version submission.
24. [ ] Privacy policy URL and terms (EULA) linked in App Store Connect and on the paywall.
