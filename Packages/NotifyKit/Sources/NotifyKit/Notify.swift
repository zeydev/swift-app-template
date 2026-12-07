import Foundation
import UserNotifications

/// OS permission. Kept separate from the user's in-app "reminders on" choice
/// (Tempo F-014): the OS grant is a capability, the in-app toggle is intent.
/// Schedule only when both are true; store the in-app choice in the app.
public enum NotifyPermission: Sendable, Equatable {
    case notDetermined, denied, provisional, authorized
}

public enum NotifyError: Error, Equatable {
    case notAuthorized
    case invalidTime
}

/// Calendar weekday numbers for `DateComponents.weekday`.
/// Sunday = 1, Monday = 2, ... Saturday = 7. Monday is 2, not 1 (Tempo F-005).
public enum Weekday: Int, Sendable, CaseIterable {
    case sunday = 1, monday, tuesday, wednesday, thursday, friday, saturday
}

/// iOS suppresses every notification that arrives while the app is foregrounded
/// unless a delegate returns presentation options. A reminders feature tested
/// with the app open looks broken without this.
public final class NotifyDelegate: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    public func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound, .badge])
    }
}

public enum Notify {
    private static var center: UNUserNotificationCenter { .current() }

    /// The center holds its delegate weakly, so the strong reference lives here.
    private static let delegate = NotifyDelegate()

    /// Call once at launch, before scheduling anything.
    public static func installDelegate() {
        center.delegate = delegate
    }

    public static func permission() async -> NotifyPermission {
        switch await center.notificationSettings().authorizationStatus {
        case .notDetermined: return .notDetermined
        case .denied: return .denied
        case .provisional: return .provisional
        case .authorized, .ephemeral: return .authorized
        @unknown default: return .authorized
        }
    }

    /// Shows the system prompt once. Later calls return the stored answer.
    @discardableResult
    public static func requestPermission() async -> NotifyPermission {
        _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
        return await permission()
    }

    /// Replaces any pending request with the same identifier.
    /// Scheduling while `.notDetermined` is allowed: the request is held until the
    /// user grants permission. Scheduling while `.denied` is refused, because iOS
    /// accepts the request and then never delivers it.
    public static func schedule(id: String, title: String, body: String,
                                at components: DateComponents, repeats: Bool) async throws {
        if let hour = components.hour, !(0...23).contains(hour) { throw NotifyError.invalidTime }
        if let minute = components.minute, !(0...59).contains(minute) { throw NotifyError.invalidTime }
        if await permission() == .denied { throw NotifyError.notAuthorized }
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

    /// Cancels every pending request and confirms through the same path as `cancel`.
    @discardableResult
    public static func cancelAll() async -> Bool {
        let ids = Array(await pendingIds())
        guard !ids.isEmpty else { return true }
        return await cancel(ids: ids)
    }
}
