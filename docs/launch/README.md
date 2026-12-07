# Launch docs

Everything between a working build and a live App Store release. Do the online service setup in [../setup/checklist.md](../setup/checklist.md) first.

| File | What it is |
|---|---|
| [release-checklist.md](release-checklist.md) | Ordered steps from first TestFlight build to App Store release |
| [app-store-connect-answers.md](app-store-connect-answers.md) | Fill-in template for every App Store Connect questionnaire, with reasoning |
| [export-compliance.md](export-compliance.md) | Why `ITSAppUsesNonExemptEncryption` is `false` for this stack, and when it stops being false |
| [PrivacyInfo.xcprivacy](PrivacyInfo.xcprivacy) | App-level privacy manifest. Copy it into the app target in Xcode. |

The App Store Connect API client lives in [../../tools/](../../tools/README.md).

## Privacy manifest notes

- Copy `PrivacyInfo.xcprivacy` into the `App/` target and check that it is in the target's Copy Bundle Resources phase.
- Third-party SDKs ship their own manifests. supabase-swift, RevenueCat, PostHog and GRDB each bundle a `PrivacyInfo.xcprivacy` in their package. Do not copy their entries into the app manifest. Xcode merges them into the archive's privacy report.
- Entries marked `VERIFY` in XML comments depend on what your own code calls. Remove an entry if your app does not use that API, and add one for every new required-reason API you call.
- After archiving, open Organizer, right-click the archive, choose Generate Privacy Report, and compare it with the privacy label in App Store Connect.
