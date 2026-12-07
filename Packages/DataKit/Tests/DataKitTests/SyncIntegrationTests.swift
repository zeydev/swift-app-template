import Foundation
import Supabase
import XCTest
@testable import DataKit

/// Same shape as the demo app's `Item`, against the `items` table.
private struct SyncNote: SyncRecord {
  static let kind = "items"
  let id: String
  var title: String
}

private struct ServerRow: Decodable {
  let id: String
  let payload: [String: String]
  let client_updated_at: Int64
  let deleted_at: Int64?
}

private struct RemoteRow: Encodable {
  let id: String
  let user_id: String
  let payload: [String: String]
  let client_updated_at: Int64
  let deleted_at: Int64?
}

private struct RemoteParams: Encodable { let rows: [RemoteRow] }

/// The one test that moves a row through a real PostgREST and Postgres, because
/// everything about sync that can silently corrupt data lives on that path.
///
/// It is skipped unless you point it at a throwaway project:
///
///     supabase db reset                   # apply every migration first
///     supabase start
///     SYNC_TEST_SUPABASE_URL=http://127.0.0.1:54321 \
///     SYNC_TEST_SUPABASE_ANON_KEY=<local anon key> \
///     SYNC_TEST_SUPABASE_SERVICE_KEY=<local service key> \
///     xcodebuild test -scheme DataKit -destination 'platform=iOS Simulator,name=iPhone 16'
///
/// This repo turns email confirmation on, so the service key is what lets the
/// test create a confirmed user. Without it the test skips rather than fails.
/// Each run creates one throwaway user; the teardown deletes it, and deleting the
/// user cascades its rows.
final class SyncIntegrationTests: XCTestCase {
  func testPushPullAndConflict() async throws {
    let env = ProcessInfo.processInfo.environment
    guard let rawURL = env["SYNC_TEST_SUPABASE_URL"], !rawURL.isEmpty,
          let anonKey = env["SYNC_TEST_SUPABASE_ANON_KEY"], !anonKey.isEmpty,
          let url = URL(string: rawURL) else {
      throw XCTSkip("Set SYNC_TEST_SUPABASE_URL and SYNC_TEST_SUPABASE_ANON_KEY to run the sync integration test.")
    }
    let serviceKey = env["SYNC_TEST_SUPABASE_SERVICE_KEY"]

    let client = SupabaseClient(supabaseURL: url, supabaseKey: anonKey)
    let email = "sync-test-\(UUID().uuidString.prefix(12))@example.com".lowercased()
    // A random throwaway string for the test account. Not a credential.
    let login = "Test-\(UUID().uuidString)-1"
    let signedUp = try await client.auth.signUp(email: email, password: login)
    if signedUp.session == nil {
      // This stack requires email confirmation, so sign-up issues no session.
      guard let serviceKey, !serviceKey.isEmpty else {
        throw XCTSkip("Email confirmation is on. Pass SYNC_TEST_SUPABASE_SERVICE_KEY to create a confirmed test user.")
      }
      let admin = SupabaseClient(supabaseURL: url, supabaseKey: serviceKey)
      _ = try await admin.auth.admin.createUser(
        attributes: AdminUserAttributes(email: email, emailConfirm: true, password: login)
      )
      _ = try await client.auth.signIn(email: email, password: login)
    }
    guard let session = client.auth.currentSession else {
      throw XCTSkip("No session after sign-up and sign-in.")
    }
    let owner = session.user.id.uuidString.lowercased()

    addTeardownBlock {
      try? await client.auth.signOut(scope: .local)
      // Only the admin API can remove the user, and deleting it cascades the rows.
      if let serviceKey, !serviceKey.isEmpty, let id = UUID(uuidString: owner) {
        let admin = SupabaseClient(supabaseURL: url, supabaseKey: serviceKey)
        _ = try? await admin.auth.admin.deleteUser(id: id)
      }
    }

    let store = try LocalStore(path: nil)
    let sync = SyncEngine(client: client, store: store, kinds: [SyncNote.kind])
    try store.setOwner(owner)

    // Clocks must sit under the server's now + 5 min ceiling or they are clamped.
    let base = Int64(Date().timeIntervalSince1970 * 1000)

    // 1. A local save reaches the server.
    try store.save(SyncNote(id: "row-1", title: "local"))
    try await sync.sync()
    let pushed = try await serverRows(client, owner: owner, ids: ["row-1"])
    XCTAssertEqual(pushed.count, 1)
    XCTAssertEqual(pushed.first?.payload["title"], "local")
    XCTAssertNotNil(pushed.first?.client_updated_at, "a clock would be clamped if it were far in the future")

    // 2. A newer remote edit replaces the local row on the next pull.
    try await pushRemote(client, owner: owner, id: "row-1", title: "remote", clock: base + 1_000)
    try await sync.sync()
    XCTAssertEqual(try store.fetchAll(SyncNote.self).first?.title, "remote")

    // 3. A row written by another device is inserted.
    try await pushRemote(client, owner: owner, id: "row-2", title: "other device", clock: base + 2_000)
    try await sync.sync()
    XCTAssertEqual(try store.fetchAll(SyncNote.self).map(\.id).sorted(), ["row-1", "row-2"])

    // 4. A newer tombstone deletes locally instead of leaving a row behind.
    try await pushRemote(
      client, owner: owner, id: "row-1", title: "remote", clock: base + 3_000, deleted: true
    )
    try await sync.sync()
    XCTAssertEqual(try store.fetchAll(SyncNote.self).map(\.id), ["row-2"])

    // 5. An older clock is refused by the server, so the tombstone stands.
    try await pushRemote(client, owner: owner, id: "row-1", title: "stale", clock: base + 500)
    try await sync.sync()
    XCTAssertEqual(try store.fetchAll(SyncNote.self).map(\.id), ["row-2"])

    // The teardown deletes the user, which cascades its rows.
  }

  private func serverRows(_ client: SupabaseClient, owner: String, ids: [String]) async throws -> [ServerRow] {
    try await client.from("items")
      .select("id,payload,client_updated_at,deleted_at")
      .eq("user_id", value: owner)
      .in("id", values: ids)
      .execute()
      .value
  }

  private func pushRemote(
    _ client: SupabaseClient, owner: String, id: String, title: String,
    clock: Int64, deleted: Bool = false
  ) async throws {
    let row = RemoteRow(
      id: id, user_id: owner,
      payload: ["id": id, "title": title],
      client_updated_at: clock,
      deleted_at: deleted ? clock : nil
    )
    try await client.rpc("upsert_items_lww", params: RemoteParams(rows: [row])).execute()
  }
}
