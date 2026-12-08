import Foundation

/// When the widget should ask for a new timeline.
///
/// The app reloads timelines after every publish, so this only matters while the
/// app is not running. A stale snapshot is still worth drawing; the plan just
/// limits how long one write is trusted.
public enum TimelinePlan {
    /// No snapshot yet. Re-read soon so the first publish appears quickly even if
    /// the reload request was missed.
    public static let missingSnapshotRetry: TimeInterval = 15 * 60

    /// A snapshot with no `staleAfter`, or one whose `staleAfter` has passed.
    public static let defaultInterval: TimeInterval = 30 * 60

    public static func nextRefresh(for snapshot: WidgetSnapshot?, now: Date = .now) -> Date {
        guard let snapshot else { return now.addingTimeInterval(missingSnapshotRetry) }
        if let staleAfter = snapshot.staleAfter, staleAfter > now { return staleAfter }
        return now.addingTimeInterval(defaultInterval)
    }
}
