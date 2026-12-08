# UXKit

Rating prompt, notification primer, permission primer, biometric gate, network banner, data export and feedback. Depends on DesignKit and NotifyKit. It has no Supabase dependency: `FeedbackClient` takes an insert closure, so the app passes `AccountService.client`.

```swift
// Rating: record each cold launch, then ask after a positive moment the app chooses.
let rating = RatingPrompt(ownerId: account.userId)
rating.recordLaunch()
@Environment(\.requestReview) var requestReview      // import StoreKit
if rating.positiveMoment(appVersion: version) { requestReview() }
// Settings row. It never spends a system prompt.
Link("Rate on App Store", destination: RatingPrompt.writeReviewURL(appId: "{{ASC_APP_ID}}")!)

// Primer: only when the OS has not answered yet.
if await NotificationPrimer.shouldShow() { showPrimer = true }
.fullScreenCover(isPresented: $showPrimer) {
    NotificationPrimer(title: "Same time tomorrow?", message: "We'll remind you at 9:00 AM.") { result in
        showPrimer = false   // nil means "Not now"; the system prompt is still unused
    }
}

// Export
ExportButton("Export JSON") { try DataExport.writeJSON(items, name: "export") }
ExportButton("Export CSV") { try DataExport.writeCSV(header: ["date", "title"], rows: rows, name: "export") }

// Feedback
FeedbackView(
    client: FeedbackClient(userId: { account.userId }) { body in
        try await account.client.from("feedback").insert(["body": body]).execute()
    },
    boardURL: URL(string: "https://example.featurebase.app")
)
```

Rules:

- Call `requestReview` only from app code after `positiveMoment` returns true, never from a button tap. iOS shows at most 3 prompts a year and gives no signal that one appeared, so the gate records every ask.
- Default policy: no ask on the first launch, 7 days after install, 120 days between asks, 3 asks a year, once per app version.
- Rating state is keyed by owner (`nil` is the guest). Call `ownerChanged` on sign in and sign out.
- If the user taps "Not now" in the primer, keep the in-app reminder choice off and offer the primer again later. The system prompt shows only once.
- The public board button renders only for an https URL, and its disclosure line sits above it.
- Feedback bodies are trimmed and must be 1 to 5000 characters, matching the table check.

## Permissions, biometrics, and reachability

```swift
// Ask only while the OS has not answered yet.
if await PermissionCenter.status(for: .camera) == .notDetermined { showPrimer = true }

PermissionPrimer(kind: .photos) { result in
    showPrimer = false          // nil is "Not now"; the system prompt is still unused
}

// Lock a screen. Prompts once on appear, then leaves it to the Unlock button.
BiometricGate(reason: "Unlock your notes") { NotesList() }

// Offline bar
@State private var network = NetworkMonitor()
.task { network.start() }
NetworkBanner(monitor: network)   // or NetworkBanner() to own its monitor
```

Rules:

- `PermissionCenter.status(for:)` and `.request(_:)` return `PermissionAuthorization`. Photos `.limited` maps to `.limited`; notifications map authorized and provisional to `.authorized`.
- Add `NSCameraUsageDescription`, `NSPhotoLibraryUsageDescription`, and `NSFaceIDUsageDescription` to the app's Info.plist. A photo picker (`PhotosPicker`) needs no usage string; reading the library through `PHPhotoLibrary` does.
- `PermissionPrimer`'s Enable spends the system prompt once. Not now reports nil and never spends it. Pass `title:` or `message:` to override the default copy.
- `BiometricLock` uses `deviceOwnerAuthenticationWithBiometrics`, so there is no passcode fallback inside the gate. A cancel or failure stays locked and shows the Unlock button; `BiometricOutcome` carries the reason line.
- Call `NetworkMonitor.start()` once. It is idempotent, updates on the main actor, and cancels the monitor on deinit.
