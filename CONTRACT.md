# Template contract

Every builder reads this file first. It fixes the names and interfaces that packages share, so parts built in parallel fit together. Do not change it. If you need a change, write it under "Requested contract changes" in your own README.

## Target

- Pure SwiftUI iOS app template. iOS 17+, `swift-tools-version: 5.10`, Swift language mode 5 with `StrictConcurrency` enabled as an upcoming feature where it costs nothing.
- Each package is a local Swift package under `Packages/<Name>/` with `Package.swift`, `Sources/<Name>/`, `Tests/<Name>Tests/` (only for real logic), and a short `README.md`.
- This machine is Windows with no Swift toolchain. Nothing can be compiled here. Write code carefully against current SDK docs (use Context7 for supabase-swift, RevenueCat purchases-ios, PostHog posthog-ios, GRDB). Mark anything you are unsure about with `// VERIFY:`.
- Minimal code. No speculative abstractions, no protocols with one implementation unless needed for testing. Mark deliberate shortcuts with `// ponytail:` comments.
- Reference app: Tempo (an Expo app this template was distilled from). Paths that mention `tempo/mobile/` refer to that repo and are kept only as provenance.

## Packages and owners

| Package | Purpose | Depends on |
|---|---|---|
| `DesignKit` | Theme, Motion, button styles, haptics, launch intro, tab shell transition | none |
| `AccountKit` | Supabase client, email + Apple auth, session fence, account deletion | supabase-swift |
| `DataKit` | Local store with owner envelope, write queue, LWW sync engine | supabase-swift, GRDB, AccountKit |
| `BillingKit` | RevenueCat wrapper | purchases-ios |
| `TelemetryKit` | PostHog wrapper, consent + allowlist | posthog-ios |
| `NotifyKit` | Local notification helper | none |
| `UXKit` | Rating prompt, notification primer, data export, feedback screen | DesignKit, NotifyKit |
| `SharedStore` | App Group snapshot store and `WidgetBridge` for the widget | none |
| `AppConfigKit` | Reads and validates the Info.plist config keys | none |
| `ShellKit` | Legal consent gate, What's New gate, URL router | none |

The app target lives in `App/` (Swift files plus `Config.example.xcconfig`). The widget extension lives in `Widget/` and links only `SharedStore`. Backend lives in `supabase/`. Setup docs for online services live in `docs/setup/`.

## Config keys

Read from Info.plist, which the app fills from `Config.xcconfig` (git-ignored; `Config.example.xcconfig` is committed):

- `SUPABASE_URL`, `SUPABASE_ANON_KEY`
- `REVENUECAT_API_KEY` (release builds must refuse keys starting with `test_`)
- `POSTHOG_API_KEY`, `POSTHOG_HOST`
- `APP_URL_SCHEME` (deep links, e.g. `myapp`); auth callback `<scheme>://auth/callback`, password reset `<scheme>://reset-password`
- `AppGroupID` (the shared container, e.g. `group.com.you.myapp`) in both the app and widget bundles
- `PRIVACY_POLICY_URL`, `TERMS_OF_SERVICE_URL` (optional https links shown by onboarding; empty hides them)
- `APP_STORE_URL` (optional App Store link used by the Settings share row; empty hides it)

These three link keys are set directly in `project.yml` under `targets.App.info.properties`, because an xcconfig needs `$(SLASH)` to survive a `//`. The service keys stay in `Config.xcconfig`.

## Shared interfaces

AccountKit:

```swift
public struct AccountConfig { public let supabaseURL: URL; public let anonKey: String; public let urlScheme: String }
@MainActor @Observable public final class AccountService {
  public init(config: AccountConfig)
  public let client: SupabaseClient            // DataKit and the app reuse this one client
  public private(set) var userId: String?      // lowercased UUID string, nil when signed out
  public func signIn(email: String, password: String) async throws
  public func signUp(email: String, password: String) async throws
  public func signInWithApple() async throws
  public func sendPasswordReset(email: String) async throws
  public func updatePassword(_ password: String) async throws
  public func handleOpenURL(_ url: URL) async   // auth callback + reset deep links
  public func signOut() async throws
  public func deleteAccount() async -> DeletionOutcome
}
public enum DeletionOutcome { case deleted, notDeleted(String), unknown }
```

BillingKit: `BillingService(apiKey:)`, `func identify(userId: String?) async`, `var isPremium: Bool`, `func purchase(packageId:) async throws`, `func restore() async throws`. RevenueCat app user id = Supabase user id. Entitlement id: `premium`.

TelemetryKit: `Telemetry.configure(apiKey:host:)`, `Telemetry.setConsent(Bool)`, `Telemetry.identify(userId: String?)`, `Telemetry.capture(_ event: TelemetryEvent)` where `TelemetryEvent` is an app-defined enum (allowlist by construction).

## Backend contracts

Sync table shape (one per synced domain type; the template ships one example table `items`):

```
id text not null, user_id uuid not null references auth.users on delete cascade,
payload jsonb not null default '{}', client_updated_at bigint not null default 0,
deleted_at bigint, updated_at timestamptz not null default now(),
primary key (user_id, id)
```

- RLS: owner-only for authenticated, non-anonymous users. `revoke all from anon`.
- Writes go only through RPC `public.upsert_items_lww(rows jsonb) returns void`, `security invoker`. Each row in `rows` is `{id, payload, client_updated_at, deleted_at}`; `user_id` is always `auth.uid()`. A row wins only if its `client_updated_at` is greater than the stored one. Clocks above `now() + 5 minutes` (epoch ms) are clamped to that bound. A row whose `(user_id,id)` would belong to another user is refused, never re-owned. Deletes are tombstones (`deleted_at` set, row kept).
- Pull: `select * from items where user_id = auth.uid() and id > :cursor order by id limit 1000`, keyset paging until a short page.

Account deletion: edge function `delete-account`, POST with the user's JWT, body `{"operationId": "<uuid>", "appleAuthorizationCode": "<optional>"}`. Response `{"outcome": "deleted" | "not_deleted" | "unknown", "message"?: string}`. Same `operationId` retried returns the same outcome. Apple token revocation failure never blocks deletion. PostHog person purge happens before the auth user delete when `POSTHOG_PERSONAL_API_KEY` is set.

Other tables: `profiles(id uuid pk references auth.users, display_name text, created_at, updated_at)`; `user_entitlements` written only by `revenuecat-webhook` with a `snapshot_order` sequence and a `security_invoker` view `user_entitlements_active` where `expires_at` is authoritative; `posthog_identity_mappings(user_id uuid pk, distinct_id text)`; `feedback(id, user_id, body text check (length(trim(body)) > 0), created_at)`.

## Accepted changes after the build

- DataKit does not depend on AccountKit. The app calls `SyncEngine.ownerChanged(account.userId)`. `SyncEngine.init` also takes `kinds: [String]`.
- AccountKit adds `isRecoveringPassword`, `linkError`, and public `AccountError` and `AuthCallbackKind`. supabase-swift is pinned to v2 (`from: "2.5.0"`) in both AccountKit and DataKit. Move both to v3 together.
- BillingKit adds `loadOfferings()`, `packages`, `isConfigured`, and `restore()` throws `.nothingToRestore`.
- `TelemetryEvent` is a protocol the app's enum conforms to. TelemetryKit identifies with the Supabase user id, so `delete-account` purges that distinct id. The `posthog_identity_mappings` table is only needed if an app ever uses a different distinct id.
- Backend adds `account_deletion_operations` (idempotency) and two secrets: `REVENUECAT_SECRET_API_KEY` (webhook re-reads the subscriber) and `CRON_SECRET` (purge job). The PostHog host secret for `delete-account` is `POSTHOG_HOST`.
- `delete-account` does not echo `operationId`. AccountKit accepts a reply without it.
- AppConfigKit adds optional `privacyPolicyURL`, `termsOfServiceURL` and `appStoreURL`. Empty means off; a non-https value throws `.invalidURL` at launch.
- BillingKit adds `PaywallPlan(packages:eligibility:)`, a pure model with `rows`, `recommendedRow` and `isEmpty`. It does not import RevenueCat and does not replace `BillingService.isPremium`.
- TelemetryKit adds `CrashReporter.start()`, which forwards MetricKit diagnostics through `Telemetry.capture(error:properties:)` and stays behind consent.
- NotifyKit adds `PushRegistrar.register()`, `PushAppDelegate`, and the `token` and `lastError` properties.
- UXKit adds `PermissionKind`, `PermissionAuthorization`, `PermissionCenter`, `PermissionPrimer`, `BiometryKind`, `BiometricOutcome`, `BiometricLock`, `BiometricGate`, `NetworkMonitor`, `NetworkBanner`, and `RemoteImage`.
- ShellKit adds `ConsentGate` (versioned legal acceptance), `WhatsNewGate` (`shouldShow`, `markSeen`, `reset`), and `Router` (`tab`, `showsPaywall`, `handle(_:scheme:)`).
- The App target adds `OnboardingScreen`, `WhatsNewScreen`, `PaywallScreen`, `DeveloperMenu`, and `AppEnvironment`.
