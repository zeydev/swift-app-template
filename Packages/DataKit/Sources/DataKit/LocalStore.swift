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

  /// Pass nil for an in-memory store (previews, tests).
  public init(path: String?) throws {
    db = try path.map { try DatabaseQueue(path: $0) } ?? DatabaseQueue()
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

  /// Switch owner. Signed out uses "local". On sign-in, "local" rows move into the account only if
  /// the account has no rows yet. Otherwise they stay under "local", are never pushed, and show up
  /// in `localLeftoverCount()` so the app can offer a choice.
  /// ponytail: all-or-nothing adoption (Tempo's choice). No per-row merge of signed-out data.
  public func setOwner(_ userId: String?) throws {
    let next = userId ?? Self.localOwner
    if next != Self.localOwner {
      try db.write { db in
        let existing = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM records WHERE owner_id = ?", arguments: [next]) ?? 0
        if existing == 0 {
          try db.execute(sql: "UPDATE records SET owner_id = ?, dirty = 1 WHERE owner_id = ?", arguments: [next, Self.localOwner])
        }
      }
    }
    owner.withLock { $0 = next }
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
    let owner = ownerId
    try db.write { db in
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
    let (records, bad) = try db.read { db in try Self.decode(T.self, db: db, owner: owner) }
    if !bad.isEmpty { try quarantine(kind: T.kind, owner: owner, ids: bad) }
    return records
  }

  /// Live values for the owner at call time. Re-subscribe after an owner change.
  public func observe<T: SyncRecord>(_ type: T.Type) -> AsyncValueObservation<[T]> {
    let owner = ownerId
    return ValueObservation
      .tracking { db in try Self.decode(T.self, db: db, owner: owner).0 }
      .values(in: db)
  }

  private static func decode<T: SyncRecord>(_ type: T.Type, db: Database, owner: String) throws -> ([T], [String]) {
    let rows = try Row.fetchAll(db, sql: """
      SELECT id, payload FROM records
      WHERE kind = ? AND owner_id = ? AND deleted_at IS NULL AND quarantined = 0 ORDER BY id
      """, arguments: [T.kind, owner])
    let decoder = JSONDecoder()
    var bad: [String] = []
    let values: [T] = rows.compactMap { row in
      let data: Data = row["payload"]
      if let value = try? decoder.decode(T.self, from: data) { return value }
      bad.append(row["id"])
      return nil
    }
    return (values, bad)
  }

  /// Unreadable rows are flagged, never deleted, so a later app version can still read them.
  /// Quarantined rows are also never pushed.
  private func quarantine(kind: String, owner: String, ids: [String]) throws {
    try db.write { db in
      for id in ids {
        try db.execute(sql: "UPDATE records SET quarantined = 1 WHERE kind = ? AND owner_id = ? AND id = ?", arguments: [kind, owner, id])
      }
    }
  }

  // MARK: Sync internals

  struct WireRow: Codable, Sendable {
    let id: String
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
        let local = try Int64.fetchOne(db, sql: "SELECT client_updated_at FROM records WHERE kind = ? AND owner_id = ? AND id = ?", arguments: [kind, owner, r.id])
        guard SyncRules.remoteWins(localClock: local, remoteClock: r.client_updated_at) else { continue }
        try db.execute(sql: """
          INSERT OR REPLACE INTO records (kind, id, owner_id, payload, client_updated_at, deleted_at, dirty, quarantined)
          VALUES (?, ?, ?, ?, ?, ?, 0, 0)
          """, arguments: [kind, r.id, owner, try encoder.encode(r.payload), r.client_updated_at, r.deleted_at])
      }
    }
  }

  func dirtyRows(kind: String, owner: String) throws -> [WireRow] {
    try db.read { db in
      let decoder = JSONDecoder()
      return try Row.fetchAll(db, sql: """
        SELECT id, payload, client_updated_at, deleted_at FROM records
        WHERE kind = ? AND owner_id = ? AND dirty = 1 AND quarantined = 0
        """, arguments: [kind, owner]).map { row in
        let data: Data = row["payload"]
        return WireRow(id: row["id"], payload: try decoder.decode(AnyJSON.self, from: data),
                       client_updated_at: row["client_updated_at"], deleted_at: row["deleted_at"])
      }
    }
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
