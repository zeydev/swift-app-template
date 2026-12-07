import XCTest
@testable import DataKit

final class SyncRulesTests: XCTestCase {
  func testEditClockUsesNowWhenAhead() {
    XCTAssertEqual(SyncRules.nextEditClock(previous: 100, now: 500), 500)
    XCTAssertEqual(SyncRules.nextEditClock(previous: nil, now: 500), 500)
  }

  func testEditClockMovesPastFutureClock() {
    // A record stamped by a device whose clock ran far ahead still accepts a newer edit.
    XCTAssertEqual(SyncRules.nextEditClock(previous: 9_000, now: 500), 9_001)
    XCTAssertEqual(SyncRules.nextEditClock(previous: 500, now: 500), 501)
  }

  func testMergeHigherOrEqualClockWins() {
    XCTAssertTrue(SyncRules.remoteWins(localClock: nil, remoteClock: 0))
    XCTAssertTrue(SyncRules.remoteWins(localClock: 10, remoteClock: 11))
    // A tie goes to the remote so both devices converge on the stored row.
    XCTAssertTrue(SyncRules.remoteWins(localClock: 10, remoteClock: 10))
    XCTAssertFalse(SyncRules.remoteWins(localClock: 10, remoteClock: 9))
  }

  func testEditClockClampsAtTheTop() {
    // A corrupt server value must not trap the app on the next local edit.
    XCTAssertEqual(SyncRules.nextEditClock(previous: .max, now: 500), .max)
    XCTAssertEqual(SyncRules.nextEditClock(previous: .max - 1, now: 500), .max)
  }
}
