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
  private var retryCount = 0

  static let pageSize = 1000
  static let pushBatch = 500

  /// `kinds`: every `SyncRecord.kind` to sync, e.g. `[Item.kind]`.
  public init(client: SupabaseClient, store: LocalStore, kinds: [String]) {
    self.client = client
    self.store = store
    // `kind` becomes a PostgREST path and an RPC name, so a dynamic value could
    // reach any endpoint. Static values are fine; a typo is caught here instead.
    let valid = kinds.filter { $0.range(of: "^[a-z][a-z0-9_]{0,62}$", options: .regularExpression) != nil }
    assert(valid.count == kinds.count, "SyncEngine kinds must be lowercase table names: \(kinds)")
    self.kinds = valid
  }

  /// Call whenever `AccountService.userId` changes (including nil on sign-out).
  /// Bumps the revision so in-flight work for the old owner stops before its next write.
  public func ownerChanged(_ userId: String?) async throws {
    revision.withLock { $0 += 1 }
    running?.cancel()
    debounce?.cancel()
    retryCount = 0
    try store.setOwner(userId)
    if userId != nil { scheduleSync(delay: .zero) }
  }

  /// Debounced sync after local writes. Call it after each `store.save` / `store.delete`.
  /// A failed run retries a few times with a growing delay, then waits for the
  /// next write or foreground so a permanently bad row cannot spin.
  public func scheduleSync(delay: Duration = .seconds(2)) {
    debounce?.cancel()
    debounce = Task { [weak self] in
      try? await Task.sleep(for: delay)
      guard !Task.isCancelled, let self else { return }
      do {
        try await self.sync()
        await self.succeeded()
      } catch is CancellationError {
        return
      } catch {
        await self.failed()
      }
    }
  }

  private func succeeded() { retryCount = 0 }

  private func failed() {
    guard retryCount < 3 else { return }
    retryCount += 1
    scheduleSync(delay: .seconds(15 * retryCount))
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

      // One kind failing must not stop the others. A missing table or one rejected
      // row used to abort every kind and leave sync dead until the app restarted.
      var failures: [Error] = []
      var pullFailed = false

      for kind in kinds {
        do {
          _ = try await Self.pull(
            client: client, store: store, kind: kind, owner: owner, check: check, stillValid: stillValid
          )
        } catch is CancellationError {
          throw CancellationError()
        } catch {
          failures.append(error)
          pullFailed = true
        }
      }

      // Adopt rows written before sign-in only when the account is provably
      // empty on the server. Local emptiness alone is not proof: an account
      // with rows on another device looks empty here until the pull lands.
      // An empty pull that still failed to complete is not proof either.
      if !pullFailed, !kinds.isEmpty, kinds.allSatisfy({ store.localLeftoverCountNoThrow(owner: owner) == 0 }) {
        try? store.adoptLocalRows(into: owner)
      }

      for kind in kinds {
        do {
          try check()
          let rows = try store.dirtyRows(kind: kind, owner: owner)
          for start in stride(from: 0, to: rows.count, by: Self.pushBatch) {
            try check()
            let batch = Array(rows[start ..< min(start + Self.pushBatch, rows.count)])
            try await client.rpc("upsert_\(kind)_lww", params: PushParams(rows: batch)).execute()
          }
          try check()
          try store.markPushed(kind: kind, owner: owner, rows: rows)
        } catch is CancellationError {
          throw CancellationError()
        } catch {
          failures.append(error)
        }
      }

      // Report the first failure so the caller retries, after the healthy kinds ran.
      if let first = failures.first { throw first }
    }
    running = task
    try await task.value
  }

  private struct PushParams: Encodable, Sendable { let rows: [LocalStore.WireRow] }

  /// Keyset paging by id until a short page. RLS limits rows to auth.uid(); the eq filter is a second fence.
  /// Returns how many rows the server sent, which the caller uses to decide adoption.
  private static func pull(client: SupabaseClient, store: LocalStore, kind: String, owner: String,
                           check: () throws -> Void, stillValid: @escaping @Sendable () -> Bool) async throws -> Int {
    var cursor = ""
    var total = 0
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
      total += page.count
      try store.applyRemote(kind: kind, owner: owner, rows: page, stillValid: stillValid)
      guard page.count == pageSize, let last = page.last else { return total }
      cursor = last.id
    }
  }
}
