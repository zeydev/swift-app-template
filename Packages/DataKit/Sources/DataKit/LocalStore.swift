import Foundation
import GRDB
import Supabase
import os

/// A synced value type. `kind` maps to server table `<kind>` and RPC `upsert_<kind>_lww`.
public protocol SyncRecord: Codable, Sendable {
  static var kind: String { get }
  var id: String { get }
}

/// Local-first store. Every row carries an owner id, and reads and writes only touch the current owner.
/// GRDB's DatabaseQueue serializes all writes, so there is no extra write queue.
public final class LocalStore: Sendable {
  public static let localOwner = "local"

  let db: DatabaseQueue
  private let owner = OSAllocatedUnfairLock(initialState: LocalStore.localOwner)
  /// Bumped on every owner change so a live observation can stop instead of
  /// streaming the previous account's rows into the UI.
  private let ownerGeneration = OSAllocatedUnfairLock(initialState: 0)

  /// Pass nil for an in-memory store (previews, tests).
  public init(path: String?) throws {
    db = try path.map { path in
      try DatabaseQueue(
        path: path,
        configuration: Configuration().with {
          $0.prepareDatabase { db in
            // The database holds synced user data, so it stays unavailable on a
            // locked device instead of leaking through the filesystem.
            try db.execute(sql: "PRAGMA journal_mode = WAL")
          }
        }
      )
    } ?? DatabaseQueue()
    if let path {
      // Best effort: file protection must not stop the app opening on a platform
      // or filesystem that rejects the attribute, and the WAL pragma above is
      // the primary protection.
      try? FileManager.default.setAttributes(
        [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
        ofItemAtPath: path
      )
    }
    try Self.migrator.migrate(db)
  }

  static var migrator: DatabaseMigrator {
    var m = DatabaseMigrator()
    m.registerMigration("v1 records") { db in
      try db.create(table: "records") { t in
        t.column("kind", .text).notNull()
        t.column("id", .text).notNull()
        t.column("owner_id", .text).notNull()
        t.column("payload", .blob).notNull() // JSON bytes
        t.column("client_updated_at", .integer).notNull()
        t.column("deleted_at", .integer)
        t.column("dirty", .integer).notNull().defaults(to: 0)
        t.column("quarantined", .integer).notNull().defaults(to: 0)
        t.primaryKey(["kind", "owner_id", "id"])
      }
    }
    // Append new migrations here. Never edit a shipped one.
    return m
  }

  public var ownerId: String { owner.withLock { $0 } }

  /// Switch owner. Signed out uses "local".
  ///
  /// Signed-out rows are not adopted here. Whether the account is new is a server
  /// question, and a device that has never pulled would otherwise push its
  /// leftovers over rows the account already has somewhere else. `adoptLocalRows(into:)`
  /// runs after the first pull reports nothing.
  public func setOwner(_ userId: String?) throws {
    owner.withLock { $0 = userId ?? Self.localOwner }
    ownerGeneration.withLock { $0 += 1 }
  }

  /// Moves signed-out rows into `owner`, only when the account has no local rows.
  /// Call it after a pull returns nothing, so the account is known to be new here.
  /// Returns how many rows moved.
  @discardableResult
  public func adoptLocalRows(into owner: String) throws -> Int {
    guard owner != Self.localOwner else { return 0 }
    return try db.write { db in
      let existing = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM records WHERE owner_id = ?", arguments: [owner]) ?? 0
      guard existing == 0 else { return 0 }
      try db.execute(
        sql: "UPDATE records SET owner_id = ?, dirty = 1 WHERE owner_id = ?",
        arguments: [owner, Self.localOwner]
      )
      return db.changesCount
    }
  }

  /// Removes every row for one owner, across all kinds. Call it once the server
  /// account is gone, so the device does not keep a copy of a deleted user's data.
  public func deleteAll(owner: String) throws {
    try db.write { db in
      try db.execute(sql: "DELETE FROM records WHERE owner_id = ?", arguments: [owner])
    }
  }

  /// Non-throwing leftover check for the sync adoption gate. A read failure
  /// reads as "has leftovers", so adoption stays off rather than guess.
  func localLeftoverCountNoThrow(owner: String) -> Int {
    (try? localLeftoverCount()) ?? 1
  }

  /// Signed-out rows left behind because the account already had data.
  public func localLeftoverCount() throws -> Int {
    guard ownerId != Self.localOwner else { return 0 }
    return try db.read {
      try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM records WHERE owner_id = ? AND deleted_at IS NULL", arguments: [Self.localOwner]) ?? 0
    }
  }

  public func save<T: SyncRecord>(_ record: T) throws {
    try write(kind: T.kind, id: record.id, payload: try JSONEncoder().encode(record), deleted: false)
  }

  /// Tombstone. The row stays until the server has acknowledged it.
  public func delete<T: SyncRecord>(_ type: T.Type, id: String) throws {
    try write(kind: T.kind, id: id, payload: nil, deleted: true)
  }

  private func write(kind: String, id: String, payload: Data?, deleted: Bool) throws {
    try db.write { db in
      // Read the owner inside the transaction: setOwner publishes it under the
      // same lock, so this cannot straddle an account switch.
      let owner = ownerId
      let row = try Row.fetchOne(db, sql: "SELECT client_updated_at, payload FROM records WHERE kind = ? AND owner_id = ? AND id = ?", arguments: [kind, owner, id])
      if row == nil && deleted { return }
      let previous: Int64? = row?["client_updated_at"]
      let oldPayload: Data? = row?["payload"]
      let body = payload ?? oldPayload ?? Data("{}".utf8)
      let deletedAt: Int64? = deleted ? SyncRules.nowMs() : nil
      try db.execute(sql: """
        INSERT INTO records (kind, id, owner_id, payload, client_updated_at, deleted_at, dirty, quarantined)
        VALUES (?, ?, ?, ?, ?, ?, 1, 0)
        ON CONFLICT(kind, owner_id, id) DO UPDATE SET payload = excluded.payload,
          client_updated_at = excluded.client_updated_at, deleted_at = excluded.deleted_at,
          dirty = 1, quarantined = 0
        """, arguments: [kind, id, owner, body, SyncRules.nextEditClock(previous: previous), deletedAt])
    }
  }

  public func fetchAll<T: SyncRecord>(_ type: T.Type) throws -> [T] {
    let owner = ownerId
    let (records, bad, healed) = try db.read { db in try Self.decode(T.self, db: db, owner: owner) }
    if !bad.isEmpty { try setQuarantined(true, kind: T.kind, owner: owner, ids: bad) }
    if !healed.isEmpty { try setQuarantined(false, kind: T.kind, owner: owner, ids: healed) }
    return records
  }

  /// Live values for the current owner. The stream finishes when the signed-in
  /// owner changes, so a view cannot keep rendering the previous account.
  public func observe<T: SyncRecord>(_ type: T.Type) -> AsyncStream<[T]> {
    let owner = ownerId
    let generation = ownerGeneration.withLock { $0 }
    let values = ValueObservation
      .tracking { db in try Self.decode(T.self, db: db, owner: owner).0 }
      .values(in: db)
    return AsyncStream { continuation in
      let task = Task { [ownerGeneration] in
        do {
          for try await page in values {
            guard ownerGeneration.withLock({ $0 }) == generation else { break }
            continuation.yield(page)
          }
        } catch {}
        continuation.finish()
      }
      continuation.onTermination = { _ in task.cancel() }
    }
  }

  private static func decode<T: SyncRecord>(_ type: T.Type, db: Database, owner: String) throws -> ([T], [String], [String]) {
    let rows = try Row.fetchAll(db, sql: """
      SELECT id, payload, quarantined FROM records
      WHERE kind = ? AND owner_id = ? AND deleted_at IS NULL ORDER BY id
      """, arguments: [T.kind, owner])
    let decoder = JSONDecoder()
    var bad: [String] = []
    var healed: [String] = []
    let values: [T] = rows.compactMap { row in
      let data: Data = row["payload"]
      guard let value = try? decoder.decode(T.self, from: data) else {
        bad.append(row["id"])
        return nil
      }
      let wasQuarantined: Int = row["quarantined"]
      if wasQuarantined != 0 { healed.append(row["id"]) }
      return value
    }
    return (values, bad, healed)
  }

  /// Unreadable rows are flagged, never deleted, and are not pushed. A newer app
  /// version retries them on read and clears the flag once the payload decodes.
  private func setQuarantined(_ flag: Bool, kind: String, owner: String, ids: [String]) throws {
    guard !ids.isEmpty else { return }
    try db.write { db in
      for id in ids {
        try db.execute(
          sql: "UPDATE records SET quarantined = ? WHERE kind = ? AND owner_id = ? AND id = ?",
          arguments: [flag, kind, owner, id]
        )
      }
    }
  }

  // MARK: Sync internals

  struct WireRow: Codable, Sendable {
    let id: String
    /// The owner this row belongs to. The server refuses a row that disagrees
    /// with the caller, so a push that races an account switch fails loudly
    /// instead of writing into the new account.
    let user_id: String
    let payload: AnyJSON // VERIFY: newer supabase-swift renames AnyJSON to JSONValue.
    let client_updated_at: Int64
    let deleted_at: Int64?
  }

  /// Merge one pulled page in one transaction. Throws CancellationError if `stillValid` is false.
  func applyRemote(kind: String, owner: String, rows: [WireRow], stillValid: @Sendable () -> Bool) throws {
    let encoder = JSONEncoder()
    try db.write { db in
      guard stillValid() else { throw CancellationError() }
      for r in rows {
        let local = try Row.fetchOne(
          db,
          sql: "SELECT client_updated_at, dirty FROM records WHERE kind = ? AND owner_id = ? AND id = ?",
          arguments: [kind, owner, r.id]
        )
        let localClock: Int64? = local.map { $0["client_updated_at"] }
        // A clean row has no local edit to protect, so the server's copy wins even
        // with an older clock. That is how a clock the server clamped gets corrected.
        let localDirty: Int = local.map { $0["dirty"] } ?? 0
        guard localDirty == 0 || SyncRules.remoteWins(localClock: localClock, remoteClock: r.client_updated_at) else { continue }
        try db.execute(sql: """
          INSERT OR REPLACE INTO records (kind, id, owner_id, payload, client_updated_at, deleted_at, dirty, quarantined)
          VALUES (?, ?, ?, ?, ?, ?, 0, 0)
          """, arguments: [kind, r.id, owner, try encoder.encode(r.payload), r.client_updated_at, r.deleted_at])
      }
    }
  }

  func dirtyRows(kind: String, owner: String) throws -> [WireRow] {
    let decoder = JSONDecoder()
    var bad: [String] = []
    let rows: [WireRow] = try db.read { db in
      try Row.fetchAll(db, sql: """
        SELECT id, payload, client_updated_at, deleted_at FROM records
        WHERE kind = ? AND owner_id = ? AND dirty = 1 AND quarantined = 0
        """, arguments: [kind, owner]).compactMap { row in
        let data: Data = row["payload"]
        // One unreadable payload must not stop the whole kind from syncing.
        guard let payload = try? decoder.decode(AnyJSON.self, from: data) else {
          bad.append(row["id"])
          return nil
        }
        return WireRow(id: row["id"], user_id: owner, payload: payload,
                       client_updated_at: row["client_updated_at"], deleted_at: row["deleted_at"])
      }
    }
    if !bad.isEmpty { try setQuarantined(true, kind: kind, owner: owner, ids: bad) }
    return rows
  }

  /// Clear dirty only where the clock still equals what was pushed (no edit since the push began),
  /// then purge tombstones the server now has.
  func markPushed(kind: String, owner: String, rows: [WireRow]) throws {
    try db.write { db in
      for r in rows {
        try db.execute(sql: "UPDATE records SET dirty = 0 WHERE kind = ? AND owner_id = ? AND id = ? AND client_updated_at = ?",
                       arguments: [kind, owner, r.id, r.client_updated_at])
      }
      try db.execute(sql: "DELETE FROM records WHERE kind = ? AND owner_id = ? AND dirty = 0 AND deleted_at IS NOT NULL",
                     arguments: [kind, owner])
    }
  }
}
