import Foundation
import XCTest
@testable import ShellKit

final class ConsentGateTests: XCTestCase {
    private let suite = "ShellKitTests.consent"
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        defaults = nil
        super.tearDown()
    }

    func testNewUserHasNotAccepted() {
        XCTAssertFalse(ConsentGate(defaults: defaults).hasAccepted)
    }

    func testAcceptPersistsTheCurrentVersion() {
        let gate = ConsentGate(defaults: defaults)
        gate.accept()
        XCTAssertTrue(gate.hasAccepted)
        XCTAssertTrue(ConsentGate(defaults: defaults).hasAccepted)
    }

    func testAnOlderVersionDoesNotCount() {
        defaults.set("0", forKey: "legalConsentVersion")
        XCTAssertFalse(ConsentGate(defaults: defaults).hasAccepted)
    }

    func testResetClearsAcceptance() {
        let gate = ConsentGate(defaults: defaults)
        gate.accept()
        gate.reset()
        XCTAssertFalse(gate.hasAccepted)
    }
}

final class WhatsNewGateTests: XCTestCase {
    private let suite = "ShellKitTests.whatsnew"
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        defaults = nil
        super.tearDown()
    }

    func testFirstLaunchIsSilent() {
        XCTAssertFalse(WhatsNewGate.shouldShow(current: "1.0", defaults: defaults))
    }

    func testTheSameVersionStaysSilent() {
        WhatsNewGate.markSeen("1.0", defaults: defaults)
        XCTAssertFalse(WhatsNewGate.shouldShow(current: "1.0", defaults: defaults))
    }

    func testANewVersionShows() {
        WhatsNewGate.markSeen("1.0", defaults: defaults)
        XCTAssertTrue(WhatsNewGate.shouldShow(current: "1.1", defaults: defaults))
    }

    func testResetReplaysTheSameVersion() {
        WhatsNewGate.markSeen("1.0", defaults: defaults)
        WhatsNewGate.reset(defaults: defaults)
        XCTAssertTrue(WhatsNewGate.shouldShow(current: "1.0", defaults: defaults))
    }

    func testAnEmptyVersionNeverShows() {
        XCTAssertFalse(WhatsNewGate.shouldShow(current: "", defaults: defaults))
        WhatsNewGate.markSeen("", defaults: defaults)
        XCTAssertNil(defaults.string(forKey: WhatsNewGate.key))
    }
}

@MainActor
final class RouterTests: XCTestCase {
    func testWidgetLinkSelectsTheLibrary() {
        let url = URL(string: "myapp://library")!
        XCTAssertEqual(Router.route(for: url, scheme: "myapp"), .library)
    }

    func testPaywallHasTwoAliases() {
        XCTAssertEqual(Router.route(for: URL(string: "myapp://paywall")!, scheme: "myapp"), .paywall)
        XCTAssertEqual(Router.route(for: URL(string: "myapp://premium")!, scheme: "myapp"), .paywall)
    }

    func testSchemeAndHostAreCaseInsensitive() {
        let url = URL(string: "MYAPP://Paywall")!
        XCTAssertEqual(Router.route(for: url, scheme: "myapp"), .paywall)
    }

    func testAuthCallbackIsNotARoute() {
        let url = URL(string: "myapp://auth/callback?code=one")!
        XCTAssertNil(Router.route(for: url, scheme: "myapp"))
    }

    func testAnotherSchemeIsNotARoute() {
        XCTAssertNil(Router.route(for: URL(string: "other://paywall")!, scheme: "myapp"))
    }

    func testHandleUpdatesStateAndReportsOwnership() {
        let router = Router()
        XCTAssertTrue(router.handle(URL(string: "myapp://paywall")!, scheme: "myapp"))
        XCTAssertTrue(router.showsPaywall)
        XCTAssertTrue(router.handle(URL(string: "myapp://library")!, scheme: "myapp"))
        XCTAssertEqual(router.tab, 0)
        XCTAssertFalse(router.handle(URL(string: "other://paywall")!, scheme: "myapp"))
    }
}
