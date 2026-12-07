import Foundation
import UserNotifications

/// OS permission. Kept separate from the user's in-app "reminders on" choice
/// (Tempo F-014): the OS grant is a capability, the in-app toggle is intent.
/// Schedule only when both are true; store the in-app choice in the app.
public enum NotifyPermission: Sendable {
    case notDetermined, denied, authorized
}

/// Calendar weekday numbers for `DateComponents.weekday`.
/// Sunday = 1, Monday = 2, ... Saturday = 7. Monday is 2, not 1 (Tempo F-005).
public enum Weekday: Int, Sendable, CaseIterable {
    case sunday = 1, monday, tuesday, wednesday, thursday, friday, saturday
}

public enum Notify {
    private static var center: UNUserNotificationCenter { .current() }

    public static func permission() async -> NotifyPermission {
        switch await center.notificationSettings().authorizationStatus {
        case .notDetermined: return .notDetermined
        case .denied: return .denied
        default: return .authorized   // authorized, provisional, ephemeral
        }
    }

    /// Shows the system prompt once. Later calls return the stored answer.
    @discardableResult
    public static func requestPermission() async -> NotifyPermission {
        _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
        return await permission()
    }

    /// Replaces any pending request with the same identifier.
    public static func schedule(id: String, title: String, body: String,
                                at components: DateComponents, repeats: Bool) async throws {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: repeats)
        try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    /// Weekly at hour:minute on the given weekday.
    public static func scheduleWeekly(id: String, title: String, body: String,
                                      weekday: Weekday, hour: Int, minute: Int) async throws {
        var c = DateComponents()
        c.weekday = weekday.rawValue
        c.hour = hour
        c.minute = minute
        try await schedule(id: id, title: title, body: body, at: c, repeats: true)
    }

    public static func pendingIds() async -> Set<String> {
        Set(await center.pendingNotificationRequests().map(\.identifier))
    }

    /// Cancels and confirms by re-reading the pending list. iOS returns from
    /// `removePendingNotificationRequests` before removal finishes (Tempo F-011),
    /// so a caller must not assume success (F-145). Returns true only when none
    /// of the ids remain pending after a few short re-checks.
    @discardableResult
    public static func cancel(ids: [String]) async -> Bool {
        guard !ids.isEmpty else { return true }
        center.removePendingNotificationRequests(withIdentifiers: ids)
        let targets = Set(ids)
        // ponytail: fixed short backoff; Tempo uses the same bounded re-read idea.
        for delayMs in [0, 50, 150, 400] {
            if delayMs > 0 { try? await Task.sleep(nanoseconds: UInt64(delayMs) * 1_000_000) }
            if (await pendingIds()).isDisjoint(with: targets) { return true }
        }
        return false
    }

    /// Cancels every pending request and confirms the list is empty.
    @discardableResult
    public static func cancelAll() async -> Bool {
        center.removeAllPendingNotificationRequests()
        return await cancel(ids: Array(await pendingIds()))
    }
}
