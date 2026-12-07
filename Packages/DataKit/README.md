# DataKit

Local-first GRDB store plus last-write-wins sync to Supabase.

## Data model

One SQLite table holds every synced type:

`records(kind, id, owner_id, payload, client_updated_at, deleted_at, dirty, quarantined)`, primary key `(kind, owner_id, id)`.

- `kind` is the server table name. The RPC is `upsert_<kind>_lww`.
- `owner_id` is the Supabase user id, or `local` when signed out. The store only reads and writes rows for the current owner, so one account never sees or pushes another account's data.
- `payload` is the record encoded as JSON.
- `client_updated_at` is the edit clock in epoch ms: `max(now, previous + 1)`.
- `deleted_at` marks a tombstone. Tombstones are purged locally only after the server accepts them.
- `dirty` means the row has a local edit the server has not confirmed.
- `quarantined` marks rows that no longer decode. They are hidden and never pushed, but never deleted.

## Wiring

```swift
let store = try LocalStore(path: dbURL.path)
let engine = SyncEngine(client: account.client, store: store, kinds: [Item.kind])

// whenever account.userId changes:
try await engine.ownerChanged(account.userId)

// after each local write:
try store.save(item)
await engine.scheduleSync()

for try await items in store.observe(Item.self) { ... }  // re-subscribe after an owner change
```

## Adding a synced type

1. Write the struct:
   ```swift
   struct Note: SyncRecord { static let kind = "notes"; let id: String; var text: String }
   ```
2. Copy the `items` migration in `supabase/migrations/`, rename `items` to `notes` (table, policies, and `upsert_notes_lww`).
3. Add `Note.kind` to the `kinds` passed to `SyncEngine`.

No local migration is needed, because all kinds share the `records` table.

## Conflict rules

- Higher `client_updated_at` wins. A tie goes to the server's copy, on both sides, so two devices always converge. The server clamps clocks above `now() + 5 min`.
- A delete is an edit, so a newer delete beats an older save and a newer save beats an older delete.
- A sync pulls every page of every kind before it pushes anything.
- Dirty flags clear only for rows whose clock did not change during the push. Edits made mid-push go out next time.
- Signed-out data under `local` moves into an account at sign-in only if that account has no local rows yet. Otherwise it stays under `local`, is never pushed, and `localLeftoverCount()` reports it so the app can decide what to show.
- Changing the owner bumps a revision. In-flight sync work checks it before every network call and inside the write transaction, then stops.

## Not handled on purpose

- Field-level merge. The whole record wins or loses.
- Incremental pull. Each sync pulls all rows, because the contract pages by `id`, not by `updated_at`. Add an `updated_at` cursor when row counts grow large.
- Realtime subscriptions, retry with backoff, and background tasks. Call `scheduleSync()` on foreground and after writes.
- Merging leftover `local` rows into an account that already has data.
- Schema versioning of payloads. Rows that fail to decode are quarantined until an app update can read them.

## Requested contract changes

- None required. Note: the pull filter in the contract uses `user_id = auth.uid()`. DataKit also sends `eq("user_id", owner)` as a second fence alongside RLS.
