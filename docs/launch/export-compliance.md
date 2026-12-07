# Export compliance

## Answer

Set `ITSAppUsesNonExemptEncryption` to `NO` (boolean `false`) in the app's Info.plist. With that key present, App Store Connect does not ask the encryption question for each build, and no documentation upload is needed.

This is engineering evidence for the template stack. The account holder still owns the answer in App Store Connect and must recheck it when the conditions below change.

## Inventory for this stack

| Use | Where | Classification |
|---|---|---|
| Auth session at rest | supabase-swift stores the session in the Keychain | Apple OS protection. Not app-level encryption. |
| Network transport | All calls to Supabase, RevenueCat and PostHog use HTTPS through URLSession | Standard TLS provided by the OS. Exempt. |
| Sign in with Apple nonce | AccountKit makes a random nonce and hashes it with CryptoKit `SHA256` before the Apple request, then sends the raw nonce to Supabase | Random generation and hashing for authentication. Not encryption of data. |
| PKCE | supabase-swift generates a code verifier and an S256 challenge for the auth flow | Hashing for authentication. Not encryption of data. |
| Apple and RevenueCat tokens | Identity tokens and receipts are signed by Apple and verified by servers | Signatures for authentication. Not encryption. |
| Local database | GRDB on plain SQLite, protected by iOS Data Protection | OS file protection. No app cipher. |

No first-party code in the template implements a cipher, manages encryption keys, or calls an encrypt or decrypt API.

## Why this is exempt

Apple's guidance lists these as needing no export documentation:

- Encryption provided by Apple's operating system (Keychain, Data Protection, URLSession TLS, CryptoKit used for these purposes).
- Authentication, hashing and digital signatures that do not encrypt user data.

Every use above falls in one of those groups, so the answer is `NO`.

## When the answer changes

Recheck, and likely answer Yes (with the annual self-classification report or documentation), if any of these become true:

- The app encrypts user data itself, for example CryptoKit `AES.GCM.seal` or `ChaChaPoly` on payloads, end-to-end encrypted sync, or an encrypted backup.
- The app adds SQLCipher or another encrypted database.
- The app ships its own TLS stack, VPN, or a proprietary or non-standard algorithm.
- A new SDK does any of the above. Read each new SDK's export notes.

Using CryptoKit only for hashing, random numbers or signatures does not change the answer.

## References

- Apple, Complying with Encryption Export Regulations: https://developer.apple.com/documentation/security/complying_with_encryption_export_regulations
- Apple, Overview of export compliance: https://developer.apple.com/help/app-store-connect/manage-app-information/overview-of-export-compliance/
