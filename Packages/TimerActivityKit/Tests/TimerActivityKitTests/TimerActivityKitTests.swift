import XCTest
@testable import TimerActivityKit

final class TimerActivityKitTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_000_000)

    func state(elapsed: Int, target: Int?, paused: Bool = false, buffer: Int = 900) -> TimerActivityAttributes.ContentState {
        .init(elapsed: elapsed, targetSeconds: target, isPaused: paused, wrapUpBufferSeconds: buffer, now: now)
    }

    func testVirtualStartDate() {
        XCTAssertEqual(state(elapsed: 90, target: 600).virtualStartDate, now.addingTimeInterval(-90))
    }

    func testStaleDateFlipsAtTargetThenWrapUp() {
        XCTAssertEqual(state(elapsed: 100, target: 600).staleDate(now: now), now.addingTimeInterval(500))
        XCTAssertEqual(state(elapsed: 700, target: 600).staleDate(now: now), now.addingTimeInterval(800))
        XCTAssertNil(state(elapsed: 1600, target: 600).staleDate(now: now))
        XCTAssertNil(state(elapsed: 100, target: 600, paused: true).staleDate(now: now))
        XCTAssertNil(state(elapsed: 100, target: nil).staleDate(now: now))
    }

    func testPhase() {
        XCTAssertEqual(state(elapsed: 10, target: nil).phase(at: now), .countingUp)
        XCTAssertEqual(state(elapsed: 599, target: 600).phase(at: now), .countingDown)
        XCTAssertEqual(state(elapsed: 600, target: 600).phase(at: now), .overtime)
        XCTAssertEqual(state(elapsed: 1500, target: 600).phase(at: now), .wrapUp)
        // Running state advances with the clock; paused state does not.
        XCTAssertEqual(state(elapsed: 599, target: 600).phase(at: now.addingTimeInterval(5)), .overtime)
        XCTAssertEqual(state(elapsed: 599, target: 600, paused: true).phase(at: now.addingTimeInterval(5)), .countingDown)
    }

    func testFormatRemaining() {
        XCTAssertEqual(formatRemaining(65), "1:05")
        XCTAssertEqual(formatRemaining(3661), "1:01:01")
        XCTAssertEqual(formatRemaining(-5), "0:00")
    }

    func testQueueCapKeepsNewestInOrder() {
        var q: [PendingTimerAction] = []
        for i in 0..<10 { q = PendingTimerActionQueue.appending(.init(kind: .pause, activityId: "\(i)", at: now), to: q) }
        XCTAssertEqual(q.map(\.activityId), (2..<10).map(String.init))
    }

    func testDrainIsOrderedAndScopedToActivity() {
        let suite = "TimerActivityKitTests.\(UUID())"
        let queue = PendingTimerActionQueue(suiteName: suite)
        queue.record(.init(kind: .pause, activityId: "a", at: now))
        queue.record(.init(kind: .pause, activityId: "old", at: now))
        queue.record(.init(kind: .resume, activityId: "a", at: now.addingTimeInterval(1)))
        XCTAssertEqual(queue.drain(activityId: "a").map(\.kind), [.pause, .resume])
        // Another activity's tap survives: it may belong to a session still being recovered.
        XCTAssertEqual(queue.drain(activityId: "old").map(\.kind), [.pause])
        XCTAssertEqual(queue.drain(activityId: "a"), [])
        UserDefaults().removePersistentDomain(forName: suite)
    }

    func testDrainWithoutAKnownActivityKeepsTheQueue() {
        let suite = "TimerActivityKitTests.\(UUID())"
        let queue = PendingTimerActionQueue(suiteName: suite)
        queue.record(.init(kind: .pause, activityId: "a", at: now))
        XCTAssertEqual(queue.drain(activityId: nil), [])
        XCTAssertEqual(queue.drain(activityId: "a").map(\.kind), [.pause])
        UserDefaults().removePersistentDomain(forName: suite)
    }
}
