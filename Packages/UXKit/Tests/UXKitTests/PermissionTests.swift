import Foundation
import XCTest
@testable import UXKit

final class PermissionCopyTests: XCTestCase {
    func testEveryKindHasCopy() {
        // allCases is the source for settings rows and the primer, so a new kind
        // without copy would ship a blank screen.
        XCTAssertEqual(PermissionKind.allCases.count, 3)
        for kind in PermissionKind.allCases {
            XCTAssertFalse(kind.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                           "\(kind) has no title")
            XCTAssertFalse(kind.message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                           "\(kind) has no message")
            XCTAssertFalse(kind.systemImage.isEmpty, "\(kind) has no icon")
        }
    }

    func testBiometryNamesAreDistinct() {
        let kinds: [BiometryKind] = [.faceID, .touchID, .opticID, .none]
        let names = kinds.map(\.displayName)
        XCTAssertEqual(Set(names).count, kinds.count)
        XCTAssertTrue(names.allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
    }

    func testFailureOutcomesExplainThemselves() {
        // Success and a deliberate cancel show nothing; every real failure needs
        // a line, or the lock screen looks stuck.
        XCTAssertNil(BiometricOutcome.success.message)
        XCTAssertNil(BiometricOutcome.cancelled.message)
        let failures: [BiometricOutcome] = [.unavailable, .notEnrolled, .lockedOut, .failed]
        for outcome in failures {
            let message = outcome.message
            XCTAssertFalse(message?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true,
                           "\(outcome) has no message")
        }
    }
}
