# Launch checklist

Do these in order. Each step links to the detailed guide.

## Accounts and identifiers

1. [ ] Apple Developer account active, Paid Applications agreement signed. ([apple.md](apple.md), [revenuecat.md](revenuecat.md) step 1)
2. [ ] App ID registered with Sign in with Apple, the App Group enabled on both the app and widget App IDs, and Push Notifications enabled if you use remote push. URL scheme added in Xcode. ([apple.md](apple.md) steps 1 and 2)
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
13. [ ] `Store.storekit` selected in the App scheme for local purchase tests. XcodeGen regenerates the scheme, so reselect it after `xcodegen`. ([revenuecat.md](revenuecat.md) step 7)

## Analytics

14. [ ] PostHog project in the right region. Key and host in `Config.xcconfig`. ([posthog.md](posthog.md) steps 1 to 3)
15. [ ] Personal API key, project ID and host set as Supabase secrets. ([posthog.md](posthog.md) step 4)

## App surface

16. [ ] `PRIVACY_POLICY_URL`, `TERMS_OF_SERVICE_URL` and `APP_STORE_URL` set in `project.yml`. Empty hides the link; a non-https value stops the launch.
17. [ ] Onboarding copy, consent version and What's New items replaced with the real release. Bump ShellKit's `ConsentGate.version` when the terms change.
18. [ ] A language added to `App/Localizable.xcstrings`, and the camera, photo and Face ID prompts localized in `InfoPlist.xcstrings`. ([localization.md](localization.md))

## End-to-end checks

19. [ ] Fresh install shows onboarding. "Get started" stays disabled until the terms toggle is on. The choice survives a relaunch.
20. [ ] Email sign-up, confirm link, sign-in, password reset all work on a device.
21. [ ] Sign in with Apple works on a device.
22. [ ] Camera, Photos and Face ID prompts show the usage strings, and the Settings rows update after a change in iOS Settings.
23. [ ] Sandbox purchase sets `isPremium`, restore works on a fresh install, `user_entitlements_active` has a row.
24. [ ] Paywall shows localized prices, trial copy only for an eligible account, and a working Restore.
25. [ ] No analytics events before consent. Events after consent carry only allowlisted properties. A debug crash arrives as a non-fatal error when consent is on.
26. [ ] Delete account: auth user gone, synced rows gone, PostHog person gone, Apple app link revoked.
27. [ ] Widget gallery offers Compact and Detailed, and a placed widget redraws after the app publishes.
28. [ ] Offline banner appears when the network is off and clears when it returns.
29. [ ] Run every Verify section in the guides above.

## Store submission

30. [ ] Privacy nutrition label filled in and `PrivacyInfo.xcprivacy` present. ([apple.md](apple.md) step 5)
31. [ ] In-app account deletion is easy to find. ([apple.md](apple.md) step 4)
32. [ ] Subscription products attached to the first app version submission.
33. [ ] Privacy policy URL and terms (EULA) linked in App Store Connect and on the paywall.
