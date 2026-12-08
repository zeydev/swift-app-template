import Foundation
import XCTest
@testable import SharedStore

final class SharedStoreTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appending(path: "shared-store-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testRoundTrip() throws {
        let store = SharedStore(directory: directory)
        let snapshot = WidgetSnapshot(
            title: "Library",
            subtitle: "3 items",
            caption: "Updated",
            symbol: "books.vertical",
            accentHex: "A33028",
            url: URL(string: "template://library"),
            rows: [
                .init(id: "a", title: "First"),
                .init(id: "b", title: "Second", detail: "Detail"),
            ],
            updatedAt: Date(timeIntervalSince1970: 1_700_000_000),
            staleAfter: Date(timeIntervalSince1970: 1_700_003_600)
        )

        try store.write(snapshot)

        XCTAssertEqual(store.read(), snapshot)
    }

    func testNewestWriteWins() throws {
        let store = SharedStore(directory: directory)
        try store.write(WidgetSnapshot(title: "first"))
        try store.write(WidgetSnapshot(title: "second"))

        XCTAssertEqual(store.read()?.title, "second")
    }

    func testCorruptFileReadsAsNoData() throws {
        let store = SharedStore(directory: directory)
        try Data("not json".utf8).write(to: store.fileURL)

        XCTAssertNil(store.read(), "a widget must render its placeholder rather than throw")
    }

    func testClearRemovesTheSnapshot() throws {
        let store = SharedStore(directory: directory)
        try store.write(WidgetSnapshot(title: "Library"))

        store.clear()

        XCTAssertNil(store.read())
    }

    func testMissingAppGroupIsNil() {
        XCTAssertNil(SharedStore(appGroup: nil))
        XCTAssertNil(SharedStore(appGroup: ""))
    }

    func testTimelinePlan() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)

        XCTAssertEqual(
            TimelinePlan.nextRefresh(for: nil, now: now),
            now.addingTimeInterval(TimelinePlan.missingSnapshotRetry)
        )
        XCTAssertEqual(
            TimelinePlan.nextRefresh(for: WidgetSnapshot(title: "a"), now: now),
            now.addingTimeInterval(TimelinePlan.defaultInterval)
        )

        let future = now.addingTimeInterval(60)
        XCTAssertEqual(
            TimelinePlan.nextRefresh(
                for: WidgetSnapshot(title: "a", staleAfter: future), now: now
            ),
            future
        )

        let past = now.addingTimeInterval(-60)
        XCTAssertEqual(
            TimelinePlan.nextRefresh(
                for: WidgetSnapshot(title: "a", staleAfter: past), now: now
            ),
            now.addingTimeInterval(TimelinePlan.defaultInterval)
        )
    }
}
