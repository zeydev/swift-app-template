import XCTest
@testable import UXKit

final class RatingEligibilityTests: XCTestCase {
    let day: TimeInterval = 86_400
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func state(installedDaysAgo: Double = 30, launches: Int = 5) -> RatingState {
        var s = RatingState(installedAt: now.addingTimeInterval(-installedDaysAgo * day))
        s.launchCount = launches
        return s
    }

    func testEligibleAfterInstallWindow() {
        XCTAssertTrue(RatingEligibility.isEligible(state(), appVersion: "1.0", now: now))
    }

    func testNeverOnFirstSession() {
        XCTAssertFalse(RatingEligibility.isEligible(state(launches: 1), appVersion: "1.0", now: now))
    }

    func testTooSoonAfterInstall() {
        XCTAssertFalse(RatingEligibility.isEligible(state(installedDaysAgo: 3), appVersion: "1.0", now: now))
    }

    func testOncePerVersionAndCooldown() {
        var s = state(installedDaysAgo: 400)
        s.askedVersions = ["1.0"]
        s.askDates = [now.addingTimeInterval(-10 * day)]
        XCTAssertFalse(RatingEligibility.isEligible(s, appVersion: "1.0", now: now))
        XCTAssertFalse(RatingEligibility.isEligible(s, appVersion: "1.1", now: now))   // cooldown
        s.askDates = [now.addingTimeInterval(-121 * day)]
        XCTAssertTrue(RatingEligibility.isEligible(s, appVersion: "1.1", now: now))
    }

    func testYearlyCap() {
        var policy = RatingPolicy()
        policy.minDaysBetweenAsks = 0
        policy.maxAsksPerYear = 2
        var s = state(installedDaysAgo: 400)
        s.askDates = [now.addingTimeInterval(-200 * day), now.addingTimeInterval(-100 * day)]
        XCTAssertFalse(RatingEligibility.isEligible(s, policy: policy, appVersion: "2.0", now: now))
        s.askDates[0] = now.addingTimeInterval(-370 * day)
        XCTAssertTrue(RatingEligibility.isEligible(s, policy: policy, appVersion: "2.0", now: now))
    }

    @MainActor
    func testOwnerBound() {
        let defaults = UserDefaults(suiteName: "uxkit-tests-\(UUID())")!
        let installed = now.addingTimeInterval(-30 * day)
        let p = RatingPrompt(ownerId: "a", defaults: defaults)
        p.recordLaunch(now: installed)
        p.recordLaunch(now: installed.addingTimeInterval(day))   // a second day, so the count is 2
        XCTAssertTrue(p.positiveMoment(appVersion: "1.0", now: now))
        XCTAssertFalse(p.positiveMoment(appVersion: "1.0", now: now))
        p.ownerChanged("b")
        XCTAssertFalse(p.positiveMoment(appVersion: "1.0", now: now))   // fresh state for b, no launches yet
    }
}

final class FeedbackAndExportTests: XCTestCase {
    func testFeedbackBody() {
        XCTAssertNil(FeedbackBody.valid("   \n "))
        XCTAssertEqual(FeedbackBody.valid("  hi "), "hi")
        XCTAssertNil(FeedbackBody.valid(String(repeating: "a", count: 5001)))
    }

    func testCSVEscape() {
        XCTAssertEqual(DataExport.csvEscape("plain"), "plain")
        XCTAssertEqual(DataExport.csvEscape("=SUM(A1)"), "'=SUM(A1)")
        XCTAssertEqual(DataExport.csvEscape("a,\"b\""), "\"a,\"\"b\"\"\"")
    }

    @MainActor
    func testSignedOutAndInvalidNeverInsert() async {
        let client = FeedbackClient(userId: { nil }) { _ in XCTFail("insert called") }
        do { try await client.submit("hi"); XCTFail() } catch { XCTAssertEqual(error as? FeedbackError, .signedOut) }
        let signedIn = FeedbackClient(userId: { "u" }) { _ in XCTFail("insert called") }
        do { try await signedIn.submit("  "); XCTFail() } catch { XCTAssertEqual(error as? FeedbackError, .invalid) }
    }
}
