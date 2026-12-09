import Foundation

/// Reads the keys that `Info.plist` gets from `Config.xcconfig` and validates them
/// before the app builds any service. A half-configured launch fails with a
/// readable reason instead of a network error minutes later.
public struct AppConfig: Equatable, Sendable {
    public let supabaseURL: URL
    public let supabaseAnonKey: String
    public let revenueCatAPIKey: String
    public let postHogAPIKey: String
    public let postHogHost: String
    public let urlScheme: String
    public let appGroupID: String
    public let privacyPolicyURL: URL?
    public let termsOfServiceURL: URL?
    public let appStoreURL: URL?

    /// Every key the template reads. Optional keys may be empty or absent.
    public static let keys = [
        "SUPABASE_URL",
        "SUPABASE_ANON_KEY",
        "REVENUECAT_API_KEY",
        "POSTHOG_API_KEY",
        "POSTHOG_HOST",
        "APP_URL_SCHEME",
        "AppGroupID",
        "PRIVACY_POLICY_URL",
        "TERMS_OF_SERVICE_URL",
        "APP_STORE_URL",
    ]

    public init(values: [String: String], requireProductionKeys: Bool) throws {
        let cleaned = values.mapValues(Self.trimmed)
        let supabaseURL = try Self.required("SUPABASE_URL", cleaned)
        guard let url = URL(string: supabaseURL), url.scheme == "https",
              let host = url.host, host.contains(".")
        else { throw AppConfigError.invalidURL("SUPABASE_URL", supabaseURL) }

        let appGroup = try Self.required("AppGroupID", cleaned)
        guard appGroup.hasPrefix("group."), appGroup.dropFirst(6).contains(".") else {
            throw AppConfigError.invalidAppGroup(appGroup)
        }

        let revenueCat = Self.optional("REVENUECAT_API_KEY", cleaned)
        if requireProductionKeys, revenueCat.hasPrefix("test_") {
            throw AppConfigError.testKeyInRelease
        }

        self.supabaseURL = url
        self.supabaseAnonKey = try Self.required("SUPABASE_ANON_KEY", cleaned)
        self.revenueCatAPIKey = revenueCat
        self.postHogAPIKey = Self.optional("POSTHOG_API_KEY", cleaned)
        self.postHogHost = Self.optional("POSTHOG_HOST", cleaned)
        self.urlScheme = try Self.required("APP_URL_SCHEME", cleaned)
        self.appGroupID = appGroup
        self.privacyPolicyURL = try Self.optionalURL("PRIVACY_POLICY_URL", values)
        self.termsOfServiceURL = try Self.optionalURL("TERMS_OF_SERVICE_URL", values)
        self.appStoreURL = try Self.optionalURL("APP_STORE_URL", values)
    }

    /// Debug builds accept an empty or test analytics and billing setup. Release
    /// builds refuse a RevenueCat test key, which would silently sell nothing.
    public static func load(from bundle: Bundle = .main) throws -> AppConfig {
        var values: [String: String] = [:]
        for key in keys {
            values[key] = bundle.object(forInfoDictionaryKey: key) as? String
        }
        #if DEBUG
        let requireProductionKeys = false
        #else
        let requireProductionKeys = true
        #endif
        return try AppConfig(values: values, requireProductionKeys: requireProductionKeys)
    }

    private static func trimmed(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func required(_ key: String, _ values: [String: String]) throws -> String {
        let raw = values[key] ?? ""
        if raw.isEmpty { throw AppConfigError.missing(key) }
        if raw.contains("$(") || raw.contains("your-") {
            throw AppConfigError.placeholder(key)
        }
        return raw
    }

    /// Empty and placeholder values mean "off", which is what the packages expect
    /// when analytics or billing is not configured yet.
    private static func optional(_ key: String, _ values: [String: String]) -> String {
        let raw = values[key] ?? ""
        return raw.contains("$(") || raw.contains("your-") ? "" : raw
    }

    /// A link the onboarding or settings screen opens. Empty means "hide the link";
    /// a non-empty value that is not an https URL is a setup mistake worth stopping.
    private static func optionalURL(_ key: String, _ values: [String: String]) throws -> URL? {
        let raw = optional(key, values)
        guard !raw.isEmpty else { return nil }
        guard let url = URL(string: raw), url.scheme == "https", url.host?.contains(".") == true else {
            throw AppConfigError.invalidURL(key, raw)
        }
        return url
    }
}

public enum AppConfigError: Error, Equatable, Sendable {
    case missing(String)
    case placeholder(String)
    case invalidURL(String, String)
    case invalidAppGroup(String)
    case testKeyInRelease
}

extension AppConfigError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .missing(let key):
            return "Info.plist key \(key) is missing. Fill in App/Config.xcconfig."
        case .placeholder(let key):
            return "Info.plist key \(key) still holds an example value."
        case .invalidURL(let key, let value):
            return "\(key) must be an https URL, not \(value)."
        case .invalidAppGroup(let value):
            return "AppGroupID must look like group.com.example.app, not \(value)."
        case .testKeyInRelease:
            return "Release builds must not use a RevenueCat test key."
        }
    }
}
