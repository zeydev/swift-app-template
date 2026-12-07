# Engineering lessons

These rules come from bugs found in a shipped app that used this stack. Each entry gives the rule, the bug it prevents, and the template package that already enforces it. "App" means the rule is yours to keep in app code.

## Persistence and sync

1. **Tag every local record with its owner account.**
   Why: a cache with no owner was attached to whichever account signed in next, and one user's data appeared under another.
   Enforced by: DataKit (owner envelope).

2. **Bind the user id when a push is queued, and drop queued pushes when the account changes.**
   Why: a push queued for account A ran after a switch and wrote A's data into account B.
   Enforced by: DataKit (`SyncEngine.ownerChanged`).

3. **Delete with tombstones, never by removing rows.**
   Why: an old device that had not seen a delete pushed the row back, and deleted data returned.
   Enforced by: DataKit, `upsert_items_lww`.

4. **A bulk "reset" or "clear history" writes a tombstone for every record it clears.**
   Why: a reset cleared local rows only, and the next pull restored them from the cloud.
   Enforced by: App (use DataKit deletes, not a local wipe).

5. **Merge per record by edit clock on the server, not by whole-row upsert.**
   Why: a device left open overwrote settings that another device changed later.
   Enforced by: `upsert_items_lww` for synced tables. App: apply the same rule to any profile or settings row.

6. **Clamp client clocks on the server to now plus 5 minutes.**
   Why: a device with a wrong clock wrote rows that no later edit could beat.
   Enforced by: `upsert_items_lww`.

7. **Never run destructive cleanup from local state after a failed pull.**
   Why: a failed download left stale local data, and the next upload deleted newer cloud rows based on it.
   Enforced by: DataKit (no delete-missing pass). App: keep it that way.

8. **Treat a failed storage read as "unknown", never as "empty".**
   Why: one transient read failure was saved back as empty state, which made the loss permanent.
   Enforced by: App.

9. **Flush pending writes before sign out, or accept and document the window.**
   Why: an edit made inside the push debounce window was lost when sign out wiped local data.
   Enforced by: App.

10. **Show sync failure to the user and stop the pipeline on a partial failure.**
    Why: silent sync errors hid data loss for weeks, and later steps ran on half-written state.
    Enforced by: App.

## Auth and accounts

11. **Account deletion has three outcomes: deleted, not deleted, unknown. Keep local data on unknown.**
    Why: the server deleted the account before the local wipe was durable, and deleted data came back on the phone.
    Enforced by: AccountKit (`DeletionOutcome`), `delete-account`.

12. **Make account deletion idempotent with a client operation id.**
    Why: a retry after a timeout reported failure for a deletion that had already succeeded.
    Enforced by: `delete-account`, `account_deletion_operations`.

13. **Tie password reset and email links to the verified session, and handle every link type the backend sends.**
    Why: a reset link could act on a different signed-in account, and confirmation links did nothing.
    Enforced by: AccountKit (`handleOpenURL`, `AuthCallbackKind`).

14. **Map auth errors by type. Network and rate limit errors are not "wrong password".**
    Why: users who were offline were told their password was wrong and reset it for no reason.
    Enforced by: AccountKit (`AccountError`).

15. **Disable the submit button while a request runs, and always clear the loading state in every exit path.**
    Why: double taps sent duplicate sign ups, and an unexpected error left a spinner forever.
    Enforced by: App.

16. **Report sign-in success only after ownership cleanup succeeds.**
    Why: the app said "signed in" while cleanup had failed, and records made before the retry were lost.
    Enforced by: App with DataKit.

## Notifications

17. **After cancelling, re-read the pending list to confirm the notification is gone.**
    Why: Settings said reminders were off while the OS still fired them.
    Enforced by: NotifyKit.

18. **Missing preferences mean "do nothing", never "cancel all".**
    Why: a launch retry ran before saved state loaded and cancelled every reminder.
    Enforced by: App. Wait for loaded state before any reconcile.

19. **Re-read system permission on every foreground.**
    Why: a user revoked permission in Settings and the app still showed reminders as on.
    Enforced by: App.

20. **Reconcile notifications on every path that edits the source data, and on account change.**
    Why: edits made outside the Settings screen skipped rescheduling, and a previous account's reminders kept firing.
    Enforced by: App.

21. **Never turn a feature back on that the user turned off.**
    Why: a first-run flow re-enabled notifications the user had disabled.
    Enforced by: App.

## Billing

22. **Premium comes only from the store entitlement, never a stored flag.**
    Why: a cached flag kept or lost premium out of step with the real subscription.
    Enforced by: BillingKit (`premium` entitlement).

23. **Read trial length and prices from the store offering, never hardcode them.**
    Why: paywall copy promised a 7 day trial that the store configuration no longer had.
    Enforced by: BillingKit (`loadOfferings`, `packages`). App: render from them.

24. **Restore Purchases must report a result, including "nothing to restore".**
    Why: a restore button that did nothing visible is an App Review rejection risk.
    Enforced by: BillingKit (`.nothingToRestore`).

25. **Release builds refuse test store keys.**
    Why: a test key in a release build shows fake purchases.
    Enforced by: BillingKit.

## Analytics and privacy

26. **Send no events before consent, and only events from your own enum.**
    Why: free-form event names and properties leaked user text into analytics.
    Enforced by: TelemetryKit (`TelemetryEvent`, consent gate).

27. **Purge the analytics person when the account is deleted.**
    Why: account deletion left identifiable analytics data behind.
    Enforced by: `delete-account`.

28. **Ask only for permissions the app uses, each with a real reason string.**
    Why: unused microphone and background audio entitlements drew review questions.
    Enforced by: App (`Info.plist`).

29. **Add crash reporting before launch.**
    Why: production failures were invisible to the team.
    Enforced by: App.

## Timers, dates, and lifecycle

30. **Store timers as start timestamps plus recorded intervals, never as counters.**
    Why: counters drift when the app is suspended, and a resume from the lock screen lost a pause.
    Enforced by: App.

31. **Every entry point that changes timer state records the same history.**
    Why: the in-app resume recorded a pause interval but the cold-launch resume path did not.
    Enforced by: App.

32. **Group by local calendar day with `Calendar`, never by adding 86400 seconds or by UTC date.**
    Why: daylight saving days broke streaks, and exports shifted records by a day.
    Enforced by: App.

33. **Refresh "today" values on the day change and on foreground.**
    Why: Today and weekly counts went stale after midnight.
    Enforced by: App (`.NSCalendarDayChanged`, `scenePhase`).

## UI and motion

34. **Respect Reduce Motion with a static path that runs once.**
    Why: a launch splash hung forever, and completion animations played twice, when Reduce Motion resolved late.
    Enforced by: DesignKit (`Motion` takes `reduceMotion`), `LaunchIntro`.

35. **Never let a launch screen wait on an async load with no timeout.**
    Why: a stuck font load left users on the splash screen.
    Enforced by: DesignKit (`LaunchIntro`). App: keep loads bounded.

36. **Never show state by color alone, and hide covered content from VoiceOver.**
    Why: selectors were unreadable to VoiceOver, and full-screen overlays left controls behind them focusable.
    Enforced by: App (`accessibilityAddTraits(.isSelected)`, `accessibilityHidden`).

37. **Use the native control before building a custom one.**
    Why: custom scrollbars, sheets and haptics broke on one platform each, while the native prop already worked.
    Enforced by: App.

## Testing

38. **Every bug fix ships with a test that fails without it.**
    Why: several repairs regressed or were only half done, and no test caught it.
    Enforced by: Package tests. App: keep pure logic in Packages so it is testable.

39. **Test across boundaries: account switch, midnight, DST, two devices, offline.**
    Why: most confirmed bugs lived at these edges, not in the happy path.
    Enforced by: DataKit tests, pgTAP test in `supabase/`.

## Release

40. **Run the launch checklist and the security checklist on the build you submit.**
    Why: config drift between builds, such as test keys or open policies, is invisible in code review.
    Enforced by: `docs/setup/checklist.md`, `docs/SECURITY.md`.
