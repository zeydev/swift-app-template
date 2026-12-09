import XCTest
@testable import BillingKit

final class BillingRulesTests: XCTestCase {
    func testTestKeyBlockedOnlyInRelease() {
        XCTAssertTrue(BillingRules.isBlockedTestKey("test_abc", isDebugBuild: false))
        XCTAssertFalse(BillingRules.isBlockedTestKey("test_abc", isDebugBuild: true))
        XCTAssertFalse(BillingRules.isBlockedTestKey("appl_abc", isDebugBuild: false))
        // A padded key must not slip past the prefix check.
        XCTAssertTrue(BillingRules.isBlockedTestKey("  test_abc  ", isDebugBuild: false))
        XCTAssertFalse(BillingRules.isBlockedTestKey("  appl_abc  ", isDebugBuild: false))
    }

    func testOnlyEligibleShowsTrial() {
        XCTAssertFalse(TrialEligibility.unknown.mayShowFreeTrial)
        XCTAssertFalse(TrialEligibility.ineligible.mayShowFreeTrial)
        XCTAssertTrue(TrialEligibility.eligible.mayShowFreeTrial)
    }

    func testEligibilityMapping() {
        XCTAssertEqual(BillingService.map(nil, hasIntro: true), .unknown)
        XCTAssertEqual(BillingService.map(.unknown, hasIntro: true), .unknown)
        XCTAssertEqual(BillingService.map(.eligible, hasIntro: false), .ineligible)
        XCTAssertEqual(BillingService.map(.eligible, hasIntro: true), .eligible)
        XCTAssertEqual(BillingService.map(.noIntroOfferExists, hasIntro: true), .ineligible)
    }

    func testUnmappedPurchaseErrorsNeverLeakRawText() {
        let mapped = BillingService.mapPurchaseError(NSError(domain: "secret", code: 1))
        XCTAssertEqual(mapped as? BillingError, .generic)
        XCTAssertEqual(BillingService.mapPurchaseError(CancellationError()) as? BillingError, .cancelled)
    }
}
