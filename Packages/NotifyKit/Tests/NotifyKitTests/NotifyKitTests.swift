import Foundation
import XCTest
@testable import NotifyKit

final class NotifyKitTests: XCTestCase {
    func testErrorDescriptionsAreUserFacing() {
        XCTAssertEqual(
            NotifyError.notAuthorized.localizedDescription,
            "Notifications are turned off. Change this in Settings."
        )
        XCTAssertEqual(
            NotifyError.invalidTime.localizedDescription,
            "That time is not valid. Choose a time between 00:00 and 23:59."
        )
    }

    func testScheduleRejectsOutOfRangeComponents() async {
        var badHour = DateComponents()
        badHour.hour = 24
        badHour.minute = 0
        await assertThrowsInvalidTime(badHour)

        var badMinute = DateComponents()
        badMinute.hour = 9
        badMinute.minute = 60
        await assertThrowsInvalidTime(badMinute)
    }

    func testScheduleRejectsEmptyComponents() async {
        await assertThrowsInvalidTime(DateComponents())
    }

    private func assertThrowsInvalidTime(_ components: DateComponents) async {
        do {
            try await Notify.schedule(id: "t", title: "t", body: "b", at: components, repeats: false)
            XCTFail("expected invalidTime")
        } catch let error as NotifyError {
            XCTAssertEqual(error, .invalidTime)
        } catch {
            XCTFail("unexpected error \(error)")
        }
    }
}
