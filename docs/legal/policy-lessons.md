# Policy lessons

Rules learned from auditing a shipped app's policy. Each one came from a real wrong or unsupported claim.

- Describe what the shipped build does today. Do not use "may" or "in the future" to hide processing that already happens, and do not describe features that are off.
- Never claim encryption, certifications, or security controls you do not run or cannot prove. "Encrypted in transit" plus "access rules limit each account to its own records" is usually all you can verify.
- Avoid absolute claims such as "we never collect health data" if users can type free text. Say the field is optional and ask users not to enter sensitive details.
- Keep the analytics section in sync with the `TelemetryEvent` enum. Every new event group gets a policy line before release.
- Analytics consent must be a separate choice. Accepting the Terms or reading the policy is not consent.
- State exactly what analytics receives and does not receive. If the distinct id is the account id, say so; do not call it random.
- Name the trigger for each collection: when exactly a token, id, or event is created, and for which users (signed in, opted in, feature available).
- Every data category needs a retention period or a stated rule. "As long as needed" is not enough.
- Account deletion text must list what it does not remove: Apple subscriptions, Apple and RevenueCat purchase records, provider backups and logs, device-local copies, and analytics events that a purge cannot reach.
- Say plainly that deleting the account does not cancel the subscription. Put it in both the policy and the Terms, and in the delete flow.
- If deletion can end in an unknown state, say what the app does (keeps local data) and what the user should do (contact support).
- Give an export or access route that works without paying. A Premium-only export is fine as a feature, but the legal request must stay free.
- Map each data category to one legal basis. Do not use contract for analytics.
- List every vendor that receives personal data, including website vendors (hosting, fonts, web analytics, CDN beacons). Check the page source, not memory.
- Distinguish processors from independent controllers. Apple is a controller for its own services.
- Do not attribute claims to a vendor's policy unless that policy covers your use. Some vendor policies exclude customer sites.
- An App Store age rating is not age verification. Say the app does not verify age.
- Breach clauses must match each law's actual test and deadline. Do not merge different regimes into one rule.
- Change notices go out before material changes take effect, and only once the new pages are live.
- Keep internal review notes out of the published text. A renderer that refuses unresolved markers (`{{`, TODO, draft banners) stops this.
- Check the App Store privacy label against the final policy every release.
