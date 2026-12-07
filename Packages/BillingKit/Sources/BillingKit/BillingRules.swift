import Foundation

/// Three-state trial eligibility. Pure, so it can be unit tested without the SDK.
public enum TrialEligibility: Equatable, Sendable {
    case eligible, ineligible, unknown

    /// Only a confirmed `eligible` may show "free trial" copy. `unknown` must
    /// never read as a trial, and never as "charged today" either.
    public var mayShowFreeTrial: Bool { self == .eligible }
}

public enum BillingRules {
    /// Test Store keys start with "test_". Release builds must refuse them.
    /// Trim first: a stray space from a hand-edited xcconfig must not slip a
    /// test key past this check.
    public static func isBlockedTestKey(_ apiKey: String, isDebugBuild: Bool) -> Bool {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        return key.hasPrefix("test_") && !isDebugBuild
    }

    public static var isDebugBuild: Bool {
        #if DEBUG
        true
        #else
        false
        #endif
    }
}
