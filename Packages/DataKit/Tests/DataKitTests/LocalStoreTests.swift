import XCTest
@testable import DataKit

private struct Note: SyncRecord {
  static let kind = "notes"
  let id: String
  var title: String
}

/// Same table, different shape, to exercise the quarantine path.
private struct ShapeV1: SyncRecord {
  static let kind = "shapes"
  let id: String
  let a: String
}

private struct ShapeV2: SyncRecord {
  static let kind = "shapes"
  let id: String
  let b: String
}

final class LocalStoreTests: XCTestCase {
  func testSignedOutRowsAreAdoptedOnFirstSignIn() throws {
    let store = try LocalStore(path: nil)
    try store.save(Note(id: "a", title: "draft"))
    XCTAssertEqual(store.ownerId, LocalStore.localOwner)
    XCTAssertEqual(try store.dirtyRows(kind: Note.kind, owner: LocalStore.localOwner).count, 1)

    try store.setOwner("user-a")

    XCTAssertEqual(store.ownerId, "user-a")
    XCTAssertEqual(try store.fetchAll(Note.self).map(\.id), ["a"])
    XCTAssertEqual(try store.dirtyRows(kind: Note.kind, owner: "user-a").count, 1, "adopted rows must be pushed")
    XCTAssertEqual(try store.localLeftoverCount(), 0)
  }

  func testRowsStayLocalWhenTheAccountAlreadyHasData() throws {
    let store = try LocalStore(path: nil)
    try store.setOwner("user-a")
    try store.save(Note(id: "a1", title: "server row"))

    try store.setOwner(nil)
    try store.save(Note(id: "l1", title: "draft"))
    try store.setOwner("user-a")

    XCTAssertEqual(try store.fetchAll(Note.self).map(\.id), ["a1"])
    XCTAssertEqual(try store.localLeftoverCount(), 1)
  }

  func testFetchOnlySeesTheCurrentOwner() throws {
    let store = try LocalStore(path: nil)
    try store.save(Note(id: "guest", title: "guest"))
    try store.setOwner("user-a")
    try store.save(Note(id: "a1", title: "a1"))

    XCTAssertEqual(try store.fetchAll(Note.self).map(\.id), ["a1"])

    try store.setOwner("user-b")
    XCTAssertTrue(try store.fetchAll(Note.self).isEmpty, "a different account must not inherit rows")
  }

  func testPushedRowsLeaveTheQueueAndTombstonesArePurged() throws {
    let store = try LocalStore(path: nil)
    try store.save(Note(id: "a", title: "x"))

    let dirty = try store.dirtyRows(kind: Note.kind, owner: LocalStore.localOwner)
    XCTAssertEqual(dirty.count, 1)
    XCTAssertEqual(dirty.first?.user_id, LocalStore.localOwner, "every pushed row names its owner")
    try store.markPushed(kind: Note.kind, owner: LocalStore.localOwner, rows: dirty)
    XCTAssertEqual(try store.dirtyRows(kind: Note.kind, owner: LocalStore.localOwner).count, 0)

    try store.delete(Note.self, id: "a")
    XCTAssertTrue(try store.fetchAll(Note.self).isEmpty, "a tombstone is not readable")

    let tombstone = try store.dirtyRows(kind: Note.kind, owner: LocalStore.localOwner)
    XCTAssertEqual(tombstone.count, 1)
    XCTAssertNotNil(tombstone.first?.deleted_at)

    try store.markPushed(kind: Note.kind, owner: LocalStore.localOwner, rows: tombstone)
    XCTAssertEqual(try store.dirtyRows(kind: Note.kind, owner: LocalStore.localOwner).count, 0)
    XCTAssertTrue(try store.fetchAll(Note.self).isEmpty)
  }

  func testUnreadableRowsAreQuarantinedAndHealedByALaterVersion() throws {
    let store = try LocalStore(path: nil)
    try store.save(ShapeV1(id: "x", a: "old"))

    XCTAssertTrue(try store.fetchAll(ShapeV2.self).isEmpty, "an older shape cannot decode the newer payload")
    XCTAssertEqual(try store.dirtyRows(kind: ShapeV1.kind, owner: LocalStore.localOwner).count, 0,
                   "a quarantined row is not pushed")

    // The app now understands the payload, so the row comes back instead of
    // staying invisible forever.
    XCTAssertEqual(try store.fetchAll(ShapeV1.self).map(\.id), ["x"])
    XCTAssertEqual(try store.dirtyRows(kind: ShapeV1.kind, owner: LocalStore.localOwner).count, 1,
                   "healed rows are pushable again")
  }
}
