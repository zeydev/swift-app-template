# AccountKit

Supabase client, email and Apple sign-in, password reset links, a sign-out fence, and account deletion.

## Setup

1. Xcode target, Signing & Capabilities: add **Sign in with Apple**.
2. Info.plist, URL Types: add the scheme from `APP_URL_SCHEME` (for example `myapp`).
3. Supabase dashboard, Authentication, URL Configuration: add these to the redirect URL allowlist:
   - `myapp://auth/callback`
   - `myapp://reset-password`
4. Supabase dashboard, Authentication, Providers, Apple: enable it and add your bundle id to the client IDs. Native sign-in needs no secret key; the `delete-account` function needs the Apple key to revoke tokens.
5. Email templates: the default PKCE links work. Template links that use `token_hash` must point at `{{ .RedirectTo }}?token_hash={{ .TokenHash }}&type=...`.
6. Deploy the `delete-account` edge function (see `supabase/`).

Create one service and share it:

```swift
let account = AccountService(config: AccountConfig(supabaseURL: url, anonKey: key, urlScheme: "myapp"))
// In the root view:
.onOpenURL { url in Task { await account.handleOpenURL(url) } }
```

## Public API

- `client: SupabaseClient`: the one client. DataKit and the app reuse it.
- `userId: String?`: lowercased UUID, observed from auth state changes. Nil when signed out.
- `signIn(email:password:)`, `signUp(email:password:)`, `signInWithApple()`: throw `AccountError`.
- `sendPasswordReset(email:)`: emails a link to `<scheme>://reset-password`.
- `handleOpenURL(_:)`: accepts only `<scheme>://auth/callback` and `<scheme>://reset-password`. Exchanges a PKCE `code` or verifies a `token_hash`. Links with raw tokens are refused. Sets `isRecoveringPassword` for reset links and `linkError` on failure.
- `updatePassword(_:)`: needs a session. Clears `isRecoveringPassword`.
- `signOut()`: local scope only. Throws `.signOutSuperseded` if a sign-in started after the request; keep the newer session.
- `deleteAccount() -> DeletionOutcome`: Apple accounts confirm with Apple first. The operation id is kept in UserDefaults until a definite outcome, so a retry reuses it. Signs out only on `.deleted`. On `.unknown`, keep local data and send the user to support.
- `AccountError`: user-facing cases with messages. Provider error text is never shown.

Behavior notes:
- Keychain session storage, PKCE and auto refresh come from supabase-swift defaults.
- Apple's full name arrives only on the first sign-in. It is saved to user metadata `full_name` and `profiles.display_name`, best effort.

## Requested contract changes

1. Add `isRecoveringPassword: Bool` and `linkError: AccountError?` to `AccountService`. `handleOpenURL` cannot throw, so the app needs these to route a reset link and to show a bad-link message.
2. Add `public enum AccountError` and `public enum AuthCallbackKind` to the contract as shared types.
3. supabase-swift v3 renames several APIs (`authStateChanges` to `events()`, `signInWithIdToken` to `signInWithIDToken(IDTokenCredentials)`, `resetPasswordForEmail` to `resetPassword(email:options:)`, `options:` to `configuration:`, `AuthError` becomes a struct). This package pins v2 (`from: "2.5.0"`). DataKit must pin the same major version.
4. The contract's delete response does not include `operationId`. AccountKit accepts a reply without it, and treats a reply whose `operationId` differs as `.unknown`. Ask the backend owner to echo it.
