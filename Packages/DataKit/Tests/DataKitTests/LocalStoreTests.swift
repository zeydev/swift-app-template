import Supabase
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
  func testSignedOutRowsAreAdoptedOnceTheServerIsKnownEmpty() throws {
    let store = try LocalStore(path: nil)
    try store.save(Note(id: "a", title: "draft"))
    XCTAssertEqual(store.ownerId, LocalStore.localOwner)
    XCTAssertEqual(try store.dirtyRows(kind: Note.kind, owner: LocalStore.localOwner).count, 1)

    try store.setOwner("user-a")
    // Sign-in alone moves nothing: the account might already have rows elsewhere.
    XCTAssertTrue(try store.fetchAll(Note.self).isEmpty)
    XCTAssertEqual(store.ownerId, "user-a")

    let adopted = try store.adoptLocalRows(into: "user-a")

    XCTAssertEqual(adopted, 1)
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

    XCTAssertEqual(try store.adoptLocalRows(into: "user-a"), 0)
    XCTAssertEqual(try store.fetchAll(Note.self).map(\.id), ["a1"])
    XCTAssertEqual(try store.localLeftoverCount(), 1)
  }

  func testServerCopyWinsForACleanRow() throws {
    let store = try LocalStore(path: nil)
    try store.setOwner("user-a")
    try store.save(Note(id: "a1", title: "local"))

    // Acknowledge the push: the row is clean, so the server owns it from here.
    let pushed = try store.dirtyRows(kind: Note.kind, owner: "user-a")
    try store.markPushed(kind: Note.kind, owner: "user-a", rows: pushed)

    // The server stored an older clock than the device, for example because it
    // clamped a fast clock. A clean row must still take the server's copy.
    let payload = try JSONDecoder().decode(
      AnyJSON.self, from: Data(#"{"id":"a1","title":"server"}"#.utf8)
    )
    let remote = LocalStore.WireRow(
      id: "a1", user_id: "user-a", payload: payload, client_updated_at: 1, deleted_at: nil
    )
    try store.applyRemote(kind: Note.kind, owner: "user-a", rows: [remote], stillValid: { true })

    XCTAssertEqual(try store.fetchAll(Note.self).first?.title, "server")
  }

  func testFetchOnlySeesTheCurrentOwner() throws {
    let store = try LocalStore(path: nil)
    try store.setOwner("user-a")
    try store.save(Note(id: "a1", title: "a1"))

    try store.setOwner("user-b")
    try store.save(Note(id: "b1", title: "b1"))

    try store.setOwner("user-a")

    XCTAssertEqual(try store.fetchAll(Note.self).map(\.id), ["a1"], "a different account must not inherit rows")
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

  func testDeleteAllRemovesOneOwnerOnly() throws {
    let store = try LocalStore(path: nil)
    try store.setOwner("user-a")
    try store.save(Note(id: "a1", title: "a"))
    try store.setOwner("user-b")
    try store.save(Note(id: "b1", title: "b"))

    try store.setOwner("user-a")
    try store.deleteAll(owner: "user-a")
    XCTAssertTrue(try store.fetchAll(Note.self).isEmpty)

    try store.setOwner("user-b")
    XCTAssertEqual(try store.fetchAll(Note.self).map(\.id), ["b1"], "another account's rows survive")
  }

  func testPushedRowCarriesItsOwner() throws {
    let store = try LocalStore(path: nil)
    try store.setOwner("user-a")
    try store.save(Note(id: "a1", title: "a"))

    let row = try XCTUnwrap(store.dirtyRows(kind: Note.kind, owner: "user-a").first)
    let data = try JSONEncoder().encode(row)
    let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])

    // The server refuses a row whose user_id disagrees with the caller. Sending
    // the owner is what turns a cross-account write into an error.
    XCTAssertEqual(json["user_id"] as? String, "user-a")
    XCTAssertEqual(json["id"] as? String, "a1")
    XCTAssertNotNil(json["payload"])
    XCTAssertNotNil(json["client_updated_at"])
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
