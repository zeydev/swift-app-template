# Release checklist

One pass from the first TestFlight build to a live release. Do the steps in order. A step that depends on a dashboard links to the setup guide that covers it. Record each answer you give App Store Connect in [app-store-connect-answers.md](app-store-connect-answers.md).

Rule for every App Store Connect change: read the current value first, make the change, then read it back. Use the App Store Connect website or [../../tools/asc.py](../../tools/README.md).

## 1. Accounts and agreements

1. [ ] Apple Developer Program membership is active under the legal entity that will sell the app. ([../setup/apple.md](../setup/apple.md))
2. [ ] In App Store Connect, Business: the Free Apps agreement is current, and the Paid Apps agreement is signed with tax and banking complete. Subscriptions cannot go live without the Paid Apps agreement, even if every other item is done.
3. [ ] EU Digital Services Act trader status is declared on App Information. An app that sells subscriptions is a trader. The declaration must name the account holder, and Apple publishes the trader's name, address, phone and email on EU product pages.

## 2. Identifiers and capabilities

4. [ ] App ID `{{BUNDLE_ID}}` is registered with Sign in with Apple. The URL scheme `{{APP_URL_SCHEME}}` is set in the target. ([../setup/apple.md](../setup/apple.md) steps 1 and 2)
5. [ ] The App Store Connect app record exists with the same bundle ID. Note its numeric Apple ID as `{{ASC_APP_ID}}`.
6. [ ] All online services are set up and verified. ([../setup/checklist.md](../setup/checklist.md) steps 1 to 20)

## 3. Build settings

7. [ ] `Config.xcconfig` for Release has production values: an HTTPS `SUPABASE_URL`, an `appl_` RevenueCat key (never `test_`), and the production PostHog key.
8. [ ] Info.plist has `ITSAppUsesNonExemptEncryption` set to `NO`. ([export-compliance.md](export-compliance.md))
9. [ ] `PrivacyInfo.xcprivacy` is in the app and widget targets, and the App Group is enabled on both App IDs. ([../../App/PrivacyInfo.xcprivacy](../../App/PrivacyInfo.xcprivacy))
10. [ ] `MARKETING_VERSION` is set, and `CURRENT_PROJECT_VERSION` is higher than every build already uploaded for that version.
11. [ ] Supported destinations match what you ship. If the app is iPhone-only, remove iPad from Supported Destinations so you do not need iPad screenshots.
12. [ ] Release has no debug-only path: no premium unlock flag, no test accounts, no logging of tokens or emails.

## 4. Archive and upload

Pick one route.

13. [ ] Local: in Xcode choose Any iOS Device, then Product, Archive. In Organizer choose Distribute App, App Store Connect, Upload. Keep automatic signing unless you have a reason not to.
14. [ ] Xcode Cloud: create a workflow with an iOS Archive action and a TestFlight (Internal Testing) post-action. The real `Config.xcconfig` is git-ignored, so store its values as Xcode Cloud secret environment variables and write the file in `ci_scripts/ci_post_clone.sh`.
15. [ ] Wait for the build to finish processing in TestFlight. Confirm the export compliance question shows as answered from Info.plist.
16. [ ] Generate the privacy report from the archive in Organizer and keep it with the release notes.

## 5. TestFlight

17. [ ] Internal testers install the build. Run the end-to-end checks in [../setup/checklist.md](../setup/checklist.md) steps 15 to 19 on this exact build, not a debug build.
18. [ ] Sandbox purchase, cancel, restore on a fresh install, and the free trial (if offered) work with a sandbox Apple account.
19. [ ] Account deletion works end to end, and the in-app text says an active subscription must be cancelled in the App Store.
20. [ ] For external testing, fill in Test Information (feedback email, beta description) and submit the build for Beta App Review.

## 6. Store listing

21. [ ] App Information: name, subtitle, primary category, and content rights. Leave the secondary category empty unless it is true. Answer content rights Yes if the app ships any third-party content (sounds, fonts, images), and only after you hold the license.
22. [ ] Version page: description, keywords, promotional text, support URL `{{SUPPORT_URL}}`, marketing URL, copyright `{{COPYRIGHT}}`.
23. [ ] Link the terms of use in the description, or set a custom EULA. Apps with subscriptions must show a terms link and a privacy policy link in the listing and on the paywall.
24. [ ] Upload screenshots for each required display size. Check Apple's current list; the largest iPhone size is required and smaller sizes scale from it. Add iPad sets only if the app runs on iPad. App previews are optional.
25. [ ] Pricing and Availability: price and territories.

## 7. Privacy

26. [ ] Publish the privacy policy at `{{PRIVACY_POLICY_URL}}` before you submit. It must describe the build you submit.
27. [ ] Fill in App Privacy from [app-store-connect-answers.md](app-store-connect-answers.md) section 5, then publish the label. ([../setup/apple.md](../setup/apple.md) step 5)
28. [ ] Compare the label, the archive privacy report and the policy. All three must describe the same data.

## 8. Age rating

29. [ ] Answer the age rating questionnaire truthfully for the content. Use the override only to raise the rating to match a minimum age in your terms. Keep the terms, the privacy policy and the rating consistent.

## 9. Subscriptions

30. [ ] Each product in the subscription group has a display name, description, price, and introductory offer if you use one. ([../setup/revenuecat.md](../setup/revenuecat.md) step 1)
31. [ ] Each product has a review screenshot of the paywall from a real build. A product stays in Missing Metadata until it has one.
32. [ ] For the first release, attach every product to the app version in its In-App Purchases and Subscriptions section. Later products can be submitted on their own.
33. [ ] The RevenueCat offering, the `premium` entitlement and the webhook are live. ([../setup/revenuecat.md](../setup/revenuecat.md))

## 10. Review requirements

34. [ ] Account deletion (Guideline 5.1.1(v)): an app that creates accounts must let users start deletion inside the app, and the control must be easy to find. ([../setup/apple.md](../setup/apple.md) step 4)
35. [ ] Sign in with Apple (Guideline 4.8): required when the app offers a third-party or social login. Email and password alone does not require it. The template ships it, so keep it working, with Apple token revocation on deletion. ([../setup/apple.md](../setup/apple.md) step 3)
36. [ ] App Review Information: contact name, phone, email, and notes. If any feature needs sign-in, either give a demo account (`{{DEMO_EMAIL}}` and its password) with Sign-in required on, or explain in the notes how a reviewer creates one. A demo account must sign in without email confirmation or a code. See [app-store-connect-answers.md](app-store-connect-answers.md) section 10.
37. [ ] Restore Purchases is visible on the paywall.

## 11. Submit and release

38. [ ] Attach the TestFlight build you tested to the version.
39. [ ] Choose the release mode: manual (you press Release after approval), automatic, or scheduled. Manual keeps launch timing in your hands. Phased release is optional.
40. [ ] Add for Review, then Submit to App Review.
41. [ ] If rejected, read the message in Resolution Center, fix only what it names, reply there, and resubmit.
42. [ ] After approval, release. Check the live product page, buy a subscription with a real account, and confirm the webhook wrote a `user_entitlements` row.
