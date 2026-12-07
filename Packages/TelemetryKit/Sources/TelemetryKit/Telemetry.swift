import Foundation
import PostHog

/// PostHog wrapper. Opted out until the user consents. Ported from Tempo
/// `src/shared/lib/posthog.ts` and `src/shared/constants/posthog.ts`.
@MainActor
public enum Telemetry {
    private static var configured = false
    private static var consent = false

    /// Call once at launch. Empty key or host leaves telemetry off.
    public static func configure(apiKey: String, host: String) {
        guard !configured, !apiKey.isEmpty, !host.isEmpty else { return }
        let config = PostHogConfig(apiKey: apiKey, host: host)
        config.optOut = true                          // nothing leaves the device before consent
        config.personProfiles = .identifiedOnly       // no anonymous person profiles
        config.disableGeoIp = true                    // VERIFY: property exists in the pinned SDK version
        config.captureApplicationLifecycleEvents = false
        config.captureScreenViews = false
        config.sessionReplay = false                  // turning on needs a privacy review
        config.preloadFeatureFlags = false            // VERIFY: name in the pinned SDK version
        PostHogSDK.shared.setup(config)
        // A persisted opt-in from an earlier launch wins over config.optOut, so
        // force the stored state to match the consent we were handed.
        PostHogSDK.shared.optOut()
        configured = true
    }

    /// Mirror the user's in-app analytics choice. Persist the choice in the app.
    public static func setConsent(_ granted: Bool) {
        consent = granted
        guard configured else { return }
        granted ? PostHogSDK.shared.optIn() : PostHogSDK.shared.optOut()
    }

    /// Pass the Supabase user id on sign-in, nil on sign-out. nil resets the
    /// distinct id so the next user does not inherit events.
    public static func identify(userId: String?) {
        guard configured else { return }
        if let userId {
            // No user properties: only the id. The backend maps it in posthog_identity_mappings.
            PostHogSDK.shared.identify(userId)
        } else {
            PostHogSDK.shared.reset()
            // reset() clears the persisted opt-out state; reapply the current choice.
            consent ? PostHogSDK.shared.optIn() : PostHogSDK.shared.optOut()
        }
    }

    public static func capture(_ event: TelemetryEvent) {
        guard configured, consent else { return }
        PostHogSDK.shared.capture(event.name, properties: event.properties.mapValues(\.raw))
    }
}
