import Foundation
import PostHog

/// PostHog wrapper. Opted out until the user consents.
///
/// Call order does not matter: `setConsent` and `identify` may run before
/// `configure`, and the stored values are applied once the SDK is set up.
@MainActor
public enum Telemetry {
    private static var configured = false
    private static var consent = false
    private static var userId: String?

    /// True when an event would actually leave the device.
    public static var isEnabled: Bool { configured && consent }

    /// Call once at launch. Empty key or host leaves telemetry off.
    public static func configure(apiKey: String, host: String) {
        let apiKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let host = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !configured, !apiKey.isEmpty, !host.isEmpty else { return }
        let config = PostHogConfig(apiKey: apiKey, host: host)
        config.optOut = true                          // nothing leaves the device before consent
        config.personProfiles = .identifiedOnly       // no anonymous person profiles
        config.disableGeoIp = true
        config.captureApplicationLifecycleEvents = false
        config.captureScreenViews = false
        config.sessionReplay = false                  // turning on needs a privacy review
        config.preloadFeatureFlags = false
        PostHogSDK.shared.setup(config)
        // A persisted opt-in from an earlier launch wins over config.optOut, so
        // restore the app's stored choice instead of forcing opt-out.
        if consent { PostHogSDK.shared.optIn() } else { PostHogSDK.shared.optOut() }
        configured = true
        if consent, let userId { PostHogSDK.shared.identify(userId) }
    }

    /// Mirror the user's in-app analytics choice. Persist the choice in the app
    /// and replay it here on every launch.
    public static func setConsent(_ granted: Bool) {
        consent = granted
        guard configured else { return }
        if granted {
            PostHogSDK.shared.optIn()
            if let userId { PostHogSDK.shared.identify(userId) }
        } else {
            PostHogSDK.shared.optOut()
        }
    }

    /// Pass the Supabase user id on sign-in, nil on sign-out. The id is held even
    /// while consent is missing, so a later opt-in starts on the right person.
    /// Sign-out clears it so the previous distinct id cannot resume on a later consent.
    public static func identify(userId: String?) {
        self.userId = userId
        guard configured else { return }
        if userId == nil {
            PostHogSDK.shared.reset()
            // reset() clears the persisted opt-out state; reapply the current choice.
            if consent { PostHogSDK.shared.optIn() } else { PostHogSDK.shared.optOut() }
            return
        }
        guard consent, let userId else { return }
        // No user properties: only the id. The backend maps it in posthog_identity_mappings.
        PostHogSDK.shared.identify(userId)
    }

    public static func capture(_ event: TelemetryEvent) {
        guard configured, consent else { return }
        PostHogSDK.shared.capture(event.name, properties: event.properties.mapValues(\.raw))
    }

    /// Reports a non-fatal error, subject to the same consent gate as events.
    /// Call it from a `do/catch` where the app would otherwise swallow the error.
    public static func capture(error: Error, properties: [String: Any]? = nil) {
        guard configured, consent else { return }
        PostHogSDK.shared.captureException(error, properties: properties)
    }
}
