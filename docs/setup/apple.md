# Apple setup

Covers the App ID, Sign in with Apple, the key for token revocation on account deletion, and App Store review requirements.

## 1. App ID capabilities

At https://developer.apple.com/account: Certificates, Identifiers and Profiles, then Identifiers.

1. Register an App ID with your bundle ID (for example `com.example.myapp`).
2. Turn on:
   - Sign in with Apple (required if you offer any third-party or email sign-in alongside it; the template offers it)
   - App Groups (required for the widget; create `group.<bundle id>` and tick it)
   - Push Notifications (required for `PushRegistrar` to get a device token; local notifications from NotifyKit do not need it)
   - Associated Domains (optional, for Universal Links in auth emails)
   - In-App Purchase is on by default
3. Register the widget's App ID, your bundle ID plus `.widget`, and tick the same App Group on it.
4. In Xcode, Signing and Capabilities, add the same capabilities to both targets.

## 2. URL scheme

In the app target Info, URL Types, add your `APP_URL_SCHEME` (for example `myapp`). The auth callback is `myapp://auth/callback` and password reset is `myapp://reset-password`.

## 3. Key for Apple token revocation

Apple requires apps with Sign in with Apple to revoke the user's Apple tokens when they delete their account. `delete-account` does this with a signed client secret.

1. Keys, then add a key. Name it, tick Sign in with Apple, click Configure, choose your App ID as the primary App ID.
2. Register and download the `.p8`. Apple lets you download it once.
3. Note the Key ID (10 characters) and your Team ID (top right of the account page).
4. Set Supabase secrets:

```
supabase secrets set APPLE_TEAM_ID=ABCDE12345
supabase secrets set APPLE_KEY_ID=XYZ9876543
supabase secrets set APPLE_CLIENT_ID=com.example.myapp
supabase secrets set APPLE_PRIVATE_KEY="$(cat AuthKey_XYZ9876543.p8)"
```

A Services ID is needed only for web Sign in with Apple. Native iOS uses the bundle ID as the client ID.

The app must send `appleAuthorizationCode` in the delete request body for Apple users. Revocation failure never blocks deletion.

## 4. Account deletion requirement

App Store Review Guideline 5.1.1(v): an app that lets users create an account must let them start account deletion inside the app. The template ships this through `AccountService.deleteAccount()`. Make the button easy to find (Settings or Profile), explain what is deleted, and tell users that an active subscription must be cancelled in the App Store separately.

## 5. Privacy nutrition label

App Store Connect: your app, then App Privacy. Fill it from the privacy label section of [`../launch/app-store-connect-answers.md`](../launch/app-store-connect-answers.md), which is the single source for every data type, purpose and linkage. Ship [`../../App/PrivacyInfo.xcprivacy`](../../App/PrivacyInfo.xcprivacy) with matching collected data types; RevenueCat, PostHog, GRDB and supabase-swift include their own manifests.

## Verify

1. Sign in with Apple works on a real device and the user appears in Supabase Authentication with provider apple.
2. Delete that account in the app. Under Settings, then Apple ID, then Sign in with Apple on the device, the app is no longer listed (may take a few minutes).
3. App Privacy in App Store Connect shows Published.
