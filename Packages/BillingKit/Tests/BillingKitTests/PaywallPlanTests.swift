import XCTest
@testable import BillingKit

final class PaywallPlanTests: XCTestCase {

    // MARK: Helpers

    private func makePackage(
        _ identifier: String,
        price: String,
        trial: TrialEligibility = .unknown
    ) -> BillingPackage {
        BillingPackage(
            id: identifier,
            productId: "com.example.apptemplate" + identifier.replacingOccurrences(of: "$rc", with: ""),
            localizedPrice: price,
            trial: trial
        )
    }

    // MARK: Ordering

    func testOrdersAnnualBeforeMonthlyBeforeLifetime() {
        let plan = PaywallPlan(packages: [
            makePackage("$rc_monthly", price: "$9.99"),
            makePackage("$rc_lifetime", price: "$149.99"),
            makePackage("$rc_annual", price: "$59.99"),
        ])

        XCTAssertEqual(plan.rows.map(\.period), [.annual, .monthly, .lifetime])
        XCTAssertEqual(plan.rows.map(\.packageId), ["$rc_annual", "$rc_monthly", "$rc_lifetime"])
    }

    // MARK: Recommendation

    func testAnnualRecommendedWhenTrialAvailable() {
        // Monthly is much cheaper per month, so only the trial can recommend annual.
        let plan = PaywallPlan(packages: [
            makePackage("$rc_monthly", price: "$4.99", trial: .ineligible),
            makePackage("$rc_annual", price: "$119.99", trial: .eligible),
        ])

        let annual = plan.rows[0]
        XCTAssertEqual(annual.period, .annual)
        XCTAssertTrue(annual.isRecommended)
        XCTAssertEqual(annual.badge, PaywallPlan.recommendedBadgeCopy)
        XCTAssertEqual(annual.trialText, PaywallPlan.freeTrialCopy)
        XCTAssertNil(annual.eligibilityNote)
        XCTAssertEqual(plan.recommendedRow?.packageId, "$rc_annual")
        XCTAssertFalse(plan.rows[1].isRecommended)
    }

    func testCheapestPerMonthRecommendedWhenNoTrial() {
        // The same prices as the trial test, with no confirmed trial anywhere, so
        // the cheaper per-month plan wins instead of the annual one.
        let plan = PaywallPlan(packages: [
            makePackage("$rc_monthly", price: "$4.99", trial: .ineligible),
            makePackage("$rc_annual", price: "$119.99", trial: .ineligible),
        ])

        XCTAssertEqual(plan.recommendedRow?.packageId, "$rc_monthly")
        XCTAssertNil(plan.rows[0].badge)
    }

    // MARK: Trial copy

    func testUnknownEligibilityGetsNeutralCopy() {
        let plan = PaywallPlan(packages: [
            makePackage("$rc_monthly", price: "$9.99"),
            makePackage("$rc_annual", price: "$59.99", trial: .unknown),
        ])

        let annual = plan.rows[0]
        XCTAssertNil(annual.trialText, "unknown must never read as a free trial")
        XCTAssertEqual(annual.eligibilityNote, PaywallPlan.neutralEligibilityCopy)
    }

    func testIneligibleHasNoTrialCopy() {
        // The package says eligible; the fresher dictionary wins.
        let plan = PaywallPlan(
            packages: [
                makePackage("$rc_monthly", price: "$9.99", trial: .ineligible),
                makePackage("$rc_annual", price: "$59.99", trial: .eligible),
            ],
            eligibility: ["$rc_annual": .ineligible]
        )

        let annual = plan.rows[0]
        XCTAssertNil(annual.trialText)
        XCTAssertNil(annual.eligibilityNote)
    }

    // MARK: Empty input

    func testEmptyInputReturnsEmptyPlan() {
        let plan = PaywallPlan(packages: [])

        XCTAssertTrue(plan.rows.isEmpty)
        XCTAssertTrue(plan.isEmpty)
        XCTAssertNil(plan.recommendedRow)
    }

    // MARK: Prices and savings

    func testPricesAreThePackageLocalizedStrings() {
        let plan = PaywallPlan(packages: [
            makePackage("$rc_monthly", price: "9,99 €"),
            makePackage("$rc_annual", price: "99,99 €"),
        ])

        XCTAssertEqual(plan.rows.map(\.price), ["99,99 €", "9,99 €"])
    }

    func testAnnualSavingsComeFromParsedPrices() {
        // 99.99 / 12 = 8.3325, which is 16.6 percent under 9.99.
        let plan = PaywallPlan(packages: [
            makePackage("$rc_monthly", price: "$9.99"),
            makePackage("$rc_annual", price: "$99.99"),
        ])

        let annual = plan.rows[0]
        XCTAssertEqual(annual.savingsPercent, 17)
        XCTAssertEqual(annual.savingsBasis, .comparedToMonthly)
    }

    func testNoSavingsWhenCurrenciesDiffer() {
        let plan = PaywallPlan(packages: [
            makePackage("$rc_monthly", price: "9,99 €"),
            makePackage("$rc_annual", price: "$99.99"),
        ])

        XCTAssertNil(plan.rows[0].savingsPercent)
        XCTAssertNil(plan.rows[0].savingsBasis)
    }

    func testLifetimeDoesNotClaimSavingsAgainstOneYear() {
        let plan = PaywallPlan(packages: [
            makePackage("$rc_annual", price: "$59.99"),
            makePackage("$rc_lifetime", price: "$149.99"),
        ])

        let lifetime = plan.rows[1]
        XCTAssertEqual(lifetime.period, .lifetime)
        XCTAssertNil(lifetime.savingsPercent)
    }
}
