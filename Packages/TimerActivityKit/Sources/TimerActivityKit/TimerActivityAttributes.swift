import ActivityKit
import Foundation
import SwiftUI

// One definition, compiled into both the app and the widget extension through
// this package, so the two copies can never drift.
public struct TimerActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable, Sendable {
        // The widget ticks natively off these, with no per-second pushes.
        // virtualStartDate = now - elapsed, so total elapsed is "time since
        // virtualStartDate" and Text(timerInterval:) counts it on its own.
        // Crossing virtualStartDate + target flips the countdown to a
        // "+overtime" count-up. While paused the widget freezes on pausedElapsed.
        public var virtualStartDate: Date
        // nil means an open-ended session that only counts up.
        // Mutable so editing the target mid-session can push an update.
        public var targetSeconds: Int?
        public var isPaused: Bool
        public var pausedElapsed: Int
        // How long past target counts as a long unattended tail. Passed in on
        // every update so app and widget never hardcode their own literal.
        public var wrapUpBufferSeconds: Int

        public init(virtualStartDate: Date, targetSeconds: Int?, isPaused: Bool, pausedElapsed: Int, wrapUpBufferSeconds: Int) {
            self.virtualStartDate = virtualStartDate
            self.targetSeconds = targetSeconds
            self.isPaused = isPaused
            self.pausedElapsed = pausedElapsed
            self.wrapUpBufferSeconds = wrapUpBufferSeconds
        }

        /// A state for `elapsed` seconds of session time as of `now`.
        public init(elapsed: Int, targetSeconds: Int?, isPaused: Bool, wrapUpBufferSeconds: Int, now: Date = Date()) {
            let e = max(0, elapsed)
            self.init(
                virtualStartDate: now.addingTimeInterval(-Double(e)),
                targetSeconds: targetSeconds,
                isPaused: isPaused,
                pausedElapsed: e,
                wrapUpBufferSeconds: wrapUpBufferSeconds
            )
        }
    }

    public var title: String
    public var accentHex: String

    public init(title: String, accentHex: String) {
        self.title = title
        self.accentHex = accentHex
    }

    /// Parsed accent for the widget. Falls back to `.accentColor`.
    public var accentColor: Color { Color(timerHex: accentHex) ?? .accentColor }
}

public enum TimerPhase: Equatable, Sendable {
    case countingUp    // no target
    case countingDown  // before target
    case overtime      // past target, inside the wrap-up buffer
    case wrapUp        // past target + buffer: show the "open the app" hint
}

public extension TimerActivityAttributes.ContentState {
    func elapsed(at now: Date) -> Int {
        isPaused ? pausedElapsed : max(0, Int(now.timeIntervalSince(virtualStartDate)))
    }

    /// The moment the countdown reaches zero.
    var targetDate: Date? {
        targetSeconds.map { virtualStartDate.addingTimeInterval(TimeInterval($0)) }
    }

    func phase(at now: Date) -> TimerPhase {
        guard let target = targetSeconds else { return .countingUp }
        let e = elapsed(at: now)
        if e < target { return .countingDown }
        return e < target + wrapUpBufferSeconds ? .overtime : .wrapUp
    }

    /// When the system should re-render the widget so the display flips while
    /// the app is backgrounded: at the target, then at target + buffer.
    func staleDate(now: Date) -> Date? {
        guard !isPaused, let target = targetSeconds else { return nil }
        let e = elapsed(at: now)
        if e < target { return now.addingTimeInterval(TimeInterval(target - e)) }
        let wrapUpAt = target + wrapUpBufferSeconds
        if e < wrapUpAt { return now.addingTimeInterval(TimeInterval(wrapUpAt - e)) }
        return nil
    }
}

/// Mirrors Text(timerInterval:)'s default showsHours behavior (hours only past
/// 60 minutes) so the paused static string and the live system-rendered number
/// never disagree on format at the same duration.
public func formatRemaining(_ seconds: Int) -> String {
    let clamped = max(0, seconds)
    let h = clamped / 3600
    let m = (clamped % 3600) / 60
    let s = clamped % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
}

extension Color {
    /// "#RRGGBB" or "RRGGBB".
    init?(timerHex hex: String) {
        let s = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        self.init(red: Double((v >> 16) & 0xff) / 255, green: Double((v >> 8) & 0xff) / 255, blue: Double(v & 0xff) / 255)
    }
}
