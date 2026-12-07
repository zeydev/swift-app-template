import Foundation
import Supabase
import os

/// Pull-then-push last-write-wins sync for the given kinds, one account at a time.
public actor SyncEngine {
  private let client: SupabaseClient
  private let store: LocalStore
  private let kinds: [String]
  private let revision = OSAllocatedUnfairLock(initialState: 0)
  private var running: Task<Void, Error>?
  private var debounce: Task<Void, Never>?

  static let pageSize = 1000
  static let pushBatch = 500

  /// `kinds`: every `SyncRecord.kind` to sync, e.g. `[Item.kind]`.
  public init(client: SupabaseClient, store: LocalStore, kinds: [String]) {
    self.client = client
    self.store = store
    self.kinds = kinds
  }

  /// Call whenever `AccountService.userId` changes (including nil on sign-out).
  /// Bumps the revision so in-flight work for the old owner stops before its next write.
  public func ownerChanged(_ userId: String?) async throws {
    revision.withLock { $0 += 1 }
    running?.cancel()
    debounce?.cancel()
    try store.setOwner(userId)
    if userId != nil { scheduleSync(delay: .zero) }
  }

  /// Debounced sync after local writes. Call it after each `store.save` / `store.delete`.
  public func scheduleSync(delay: Duration = .seconds(2)) {
    debounce?.cancel()
    debounce = Task { [weak self] in
      try? await Task.sleep(for: delay)
      guard !Task.isCancelled, let self else { return }
      try? await self.sync()
    }
  }

  /// One full pass for the current owner: pull every page of every kind, then push dirty rows.
  /// Runs are serialized: a new call waits for the previous one.
  public func sync() async throws {
    let owner = store.ownerId
    guard owner != LocalStore.localOwner else { return } // signed out: nothing leaves the device
    let rev = revision.withLock { $0 }
    let previous = running
    let task = Task { [client, store, kinds, revision] in
      _ = await previous?.result
      let stillValid: @Sendable () -> Bool = { revision.withLock { $0 } == rev && store.ownerId == owner }
      func check() throws {
        try Task.checkCancellation()
        guard stillValid() else { throw CancellationError() }
      }
      for kind in kinds {
        try await Self.pull(client: client, store: store, kind: kind, owner: owner, check: check, stillValid: stillValid)
      }
      for kind in kinds {
        try check()
        let rows = try store.dirtyRows(kind: kind, owner: owner)
        for start in stride(from: 0, to: rows.count, by: Self.pushBatch) {
          try check()
          let batch = Array(rows[start ..< min(start + Self.pushBatch, rows.count)])
          try await client.rpc("upsert_\(kind)_lww", params: PushParams(rows: batch)).execute()
        }
        try check()
        try store.markPushed(kind: kind, owner: owner, rows: rows)
      }
    }
    running = task
    try await task.value
  }

  private struct PushParams: Encodable, Sendable { let rows: [LocalStore.WireRow] }

  /// Keyset paging by id until a short page. RLS limits rows to auth.uid(); the eq filter is a second fence.
  private static func pull(client: SupabaseClient, store: LocalStore, kind: String, owner: String,
                           check: () throws -> Void, stillValid: @escaping @Sendable () -> Bool) async throws {
    var cursor = ""
    while true {
      try check()
      let page: [LocalStore.WireRow] = try await client
        .from(kind)
        .select("id,user_id,payload,client_updated_at,deleted_at")
        .eq("user_id", value: owner)
        .gt("id", value: cursor)
        .order("id", ascending: true)
        .limit(pageSize)
        .execute()
        .value
      try store.applyRemote(kind: kind, owner: owner, rows: page, stillValid: stillValid)
      guard page.count == pageSize, let last = page.last else { return }
      cursor = last.id
    }
  }
}
