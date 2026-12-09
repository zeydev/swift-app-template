import Foundation
import XCTest
@testable import AppConfigKit

final class AppConfigTests: XCTestCase {
    private let valid: [String: String] = [
        "SUPABASE_URL": "https://project.supabase.co",
        "SUPABASE_ANON_KEY": "anon-key",
        "APP_URL_SCHEME": "myapp",
        "AppGroupID": "group.com.you.myapp",
        "REVENUECAT_API_KEY": "",
        "POSTHOG_API_KEY": "",
        "POSTHOG_HOST": "",
        "PRIVACY_POLICY_URL": "https://example.com/privacy",
        "TERMS_OF_SERVICE_URL": "https://example.com/terms",
        "APP_STORE_URL": "",
    ]

    private func config(
        _ overrides: [String: String] = [:], requireProductionKeys: Bool = false
    ) throws -> AppConfig {
        try AppConfig(values: valid.merging(overrides) { _, new in new },
                      requireProductionKeys: requireProductionKeys)
    }

    func testValidValues() throws {
        let config = try config()

        XCTAssertEqual(config.supabaseURL.absoluteString, "https://project.supabase.co")
        XCTAssertEqual(config.supabaseAnonKey, "anon-key")
        XCTAssertEqual(config.urlScheme, "myapp")
        XCTAssertEqual(config.appGroupID, "group.com.you.myapp")
        XCTAssertEqual(config.revenueCatAPIKey, "")
        XCTAssertEqual(config.postHogAPIKey, "")
        XCTAssertEqual(config.postHogHost, "")
        XCTAssertEqual(config.privacyPolicyURL?.absoluteString, "https://example.com/privacy")
        XCTAssertEqual(config.termsOfServiceURL?.absoluteString, "https://example.com/terms")
    }

    func testMissingKey() {
        var values = valid
        values.removeValue(forKey: "SUPABASE_ANON_KEY")

        XCTAssertThrowsError(try AppConfig(values: values, requireProductionKeys: false)) {
            XCTAssertEqual($0 as? AppConfigError, .missing("SUPABASE_ANON_KEY"))
        }
    }

    func testPlaceholderIsRejected() {
        XCTAssertThrowsError(try config(["SUPABASE_URL": "$(SUPABASE_URL)"])) {
            XCTAssertEqual($0 as? AppConfigError, .placeholder("SUPABASE_URL"))
        }
    }

    func testExampleValueIsRejected() {
        XCTAssertThrowsError(try config(["APP_URL_SCHEME": "your-scheme"])) {
            XCTAssertEqual($0 as? AppConfigError, .placeholder("APP_URL_SCHEME"))
        }
    }

    func testURLMustBeHTTPS() {
        XCTAssertThrowsError(try config(["SUPABASE_URL": "http://project.supabase.co"])) {
            guard let error = $0 as? AppConfigError,
                  case .invalidURL("SUPABASE_URL", _) = error else {
                return XCTFail("unexpected error \($0)")
            }
        }
        XCTAssertThrowsError(try config(["SUPABASE_URL": "https://localhost"])) {
            guard let error = $0 as? AppConfigError,
                  case .invalidURL("SUPABASE_URL", _) = error else {
                return XCTFail("unexpected error \($0)")
            }
        }
    }

    func testAppGroupShape() {
        XCTAssertThrowsError(try config(["AppGroupID": "com.you.myapp"])) {
            XCTAssertEqual($0 as? AppConfigError, .invalidAppGroup("com.you.myapp"))
        }
        XCTAssertThrowsError(try config(["AppGroupID": "group.nodot"])) {
            XCTAssertEqual($0 as? AppConfigError, .invalidAppGroup("group.nodot"))
        }
    }

    func testReleaseRefusesATestKey() {
        XCTAssertThrowsError(
            try config(["REVENUECAT_API_KEY": "test_abc"], requireProductionKeys: true)
        ) {
            XCTAssertEqual($0 as? AppConfigError, .testKeyInRelease)
        }
        XCTAssertNoThrow(try config(["REVENUECAT_API_KEY": "test_abc"]))
        XCTAssertThrowsError(
            try config(["REVENUECAT_API_KEY": "  test_abc  "], requireProductionKeys: true)
        ) {
            XCTAssertEqual($0 as? AppConfigError, .testKeyInRelease)
        }
    }

    func testWhitespacePaddedValuesAreTrimmed() throws {
        let config = try config([
            "SUPABASE_URL": "  https://project.supabase.co  ",
            "SUPABASE_ANON_KEY": "  anon-key  ",
            "REVENUECAT_API_KEY": "  appl_abc  ",
            "POSTHOG_API_KEY": "   ",
        ])
        XCTAssertEqual(config.supabaseURL.absoluteString, "https://project.supabase.co")
        XCTAssertEqual(config.supabaseAnonKey, "anon-key")
        XCTAssertEqual(config.revenueCatAPIKey, "appl_abc")
        XCTAssertEqual(config.postHogAPIKey, "")
    }

    func testOptionalPlaceholdersMeanOff() throws {
        let config = try config([
            "REVENUECAT_API_KEY": "your-revenuecat-key",
            "POSTHOG_API_KEY": "$(POSTHOG_API_KEY)",
        ])

        XCTAssertEqual(config.revenueCatAPIKey, "")
        XCTAssertEqual(config.postHogAPIKey, "")
    }

    func testMissingOptionalKeysAreEmpty() throws {
        var values = valid
        values.removeValue(forKey: "POSTHOG_HOST")

        let config = try AppConfig(values: values, requireProductionKeys: false)

        XCTAssertEqual(config.postHogHost, "")
    }

    func testPolicyURLsAreOptionalButValidated() throws {
        var values = valid
        values["PRIVACY_POLICY_URL"] = ""
        values["TERMS_OF_SERVICE_URL"] = ""

        let config = try AppConfig(values: values, requireProductionKeys: false)

        XCTAssertNil(config.privacyPolicyURL)
        XCTAssertNil(config.termsOfServiceURL)
        XCTAssertNil(config.appStoreURL)
        XCTAssertThrowsError(try self.config(["PRIVACY_POLICY_URL": "http://example.com/privacy"])) {
            guard let error = $0 as? AppConfigError,
                  case .invalidURL("PRIVACY_POLICY_URL", _) = error else {
                return XCTFail("unexpected error \($0)")
            }
        }
    }

    func testErrorMessagesAreReadable() {
        XCTAssertEqual(
            AppConfigError.missing("SUPABASE_URL").localizedDescription,
            "Info.plist key SUPABASE_URL is missing. Fill in App/Config.xcconfig."
        )
        XCTAssertEqual(
            AppConfigError.testKeyInRelease.localizedDescription,
            "Release builds must not use a RevenueCat test key."
        )
    }
}
