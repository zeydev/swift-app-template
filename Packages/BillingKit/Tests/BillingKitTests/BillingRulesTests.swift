import XCTest
@testable import BillingKit

final class BillingRulesTests: XCTestCase {
    func testTestKeyBlockedOnlyInRelease() {
        XCTAssertTrue(BillingRules.isBlockedTestKey("test_abc", isDebugBuild: false))
        XCTAssertFalse(BillingRules.isBlockedTestKey("test_abc", isDebugBuild: true))
        XCTAssertFalse(BillingRules.isBlockedTestKey("appl_abc", isDebugBuild: false))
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
}
