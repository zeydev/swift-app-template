import ActivityKit
import SwiftUI
import TimerActivityKit
import WidgetKit

// MARK: - Timer display
//
// Everything ticks natively off ContentState.virtualStartDate, so no
// per-second pushes are needed. Counts down to target, then flips to a
// "+overtime" count-up (never negative). Sessions with no target count up.
// Freezes on the paused snapshot while paused.

// EARLIER ATTEMPTS (kept for anyone re-litigating this) all tried to force an
// explicit `.frame(width:, alignment: .trailing)` around the number: `minWidth`
// (a floor, not a cap, so it never bound Text(timerInterval:), which reports
// an inflated ideal width so iOS can redraw its digits live; see Apple
// Developer Forums thread 735125), an exact `width`, minimumScaleFactor, a
// wider column, and a tighter timer range. The count-down direction responded
// to an exact width plus trailing frame. The count-up direction
// (countsDown: false) never did, through five isolated experiments.
// countsDown: false has long-documented, unresolved alignment bugs in widgets
// and Live Activities (Apple Developer Forums threads 713446, 758531). An Apple
// DTS engineer confirmed it on 758531, and the suggested fixed-width
// workaround still leaves empty space when the timer shows fewer digits.
//
// The fix is not a better frame. It is no frame at all. Every broken variant
// tried to line up the number's TRAILING edge with something. Here the number
// is a plain, naturally sized leading element followed by a Spacer and then
// fixed-size siblings, so only its leading edge is pinned and its trailing
// edge can grow or shrink into open space. Do not add a frame or alignment to
// MainTimeView. If the live count-up still misbehaves, fall back to static
// text the way the paused case already does.
struct MainTimeView: View {
    let state: TimerActivityAttributes.ContentState

    var body: some View {
        Group {
            if state.isPaused {
                Text(pausedText)
            } else if let target = state.targetDate, Date() < target {
                Text(timerInterval: state.virtualStartDate...target, countsDown: true)
            } else {
                // Past target (or no target): count up from the target moment
                // (or the start). Upper-bounded at 24h since overtime has no
                // natural ceiling.
                let from = state.targetDate ?? state.virtualStartDate
                let prefix = state.targetSeconds == nil ? "" : "+"
                Text("\(prefix)\(timerInterval: from...from.addingTimeInterval(24 * 60 * 60), countsDown: false)")
                // VERIFY: string interpolation of timerInterval: inside Text is the iOS 16+ API Tempo used; recheck on current SDK.
            }
        }
        .monospacedDigit()
        .lineLimit(1)
    }

    private var pausedText: String {
        guard let target = state.targetSeconds else { return formatRemaining(state.pausedElapsed) }
        return state.pausedElapsed >= target
            ? "+\(formatRemaining(state.pausedElapsed - target))"
            : formatRemaining(target - state.pausedElapsed)
    }
}

// MARK: - Lock screen

private struct ActionButtons: View {
    let context: ActivityViewContext<TimerActivityAttributes>
    private let size: CGFloat = 38

    var body: some View {
        HStack(spacing: 8) {
            if context.state.isPaused {
                Button(intent: ResumeTimerIntent(activityId: context.activityID)) {
                    Image(systemName: "play.fill").frame(width: size, height: size)
                }
                .accessibilityLabel("Resume")
            } else {
                Button(intent: PauseTimerIntent(activityId: context.activityID)) {
                    Image(systemName: "pause.fill").frame(width: size, height: size)
                }
                .accessibilityLabel("Pause")
            }
            Button(intent: EndTimerIntent(activityId: context.activityID)) {
                Image(systemName: "stop.fill").frame(width: size, height: size)
            }
            .accessibilityLabel("End")
        }
        .font(.system(size: 15, weight: .semibold))
        .tint(context.attributes.accentColor)
    }
}

struct TimerLockScreenView: View {
    let context: ActivityViewContext<TimerActivityAttributes>

    var body: some View {
        // Phase is read at render time. staleDate makes the system re-render
        // at the target and at the wrap-up moment.
        let wrapUp = context.state.phase(at: Date()) == .wrapUp
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text(context.attributes.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                if context.state.isPaused {
                    Text("PAUSED")
                        .font(.system(size: 9, weight: .heavy))
                        .foregroundStyle(context.attributes.accentColor)
                }
            }
            if wrapUp {
                Text("Open the app to wrap up")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            // One anchor only: the timer's leading edge (see MainTimeView).
            HStack(spacing: 10) {
                MainTimeView(state: context.state)
                    .font(.system(.title, design: .monospaced).weight(.semibold))
                    .opacity(context.state.isPaused ? 0.55 : 1)
                Spacer(minLength: 8)
                ActionButtons(context: context)
            }
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 14)
    }
}

// MARK: - Widget

struct TimerLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TimerActivityAttributes.self) { context in
            TimerLockScreenView(context: context)
                .activitySystemActionForegroundColor(context.attributes.accentColor)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Text(context.attributes.title)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        MainTimeView(state: context.state)
                            .font(.system(.title2, design: .monospaced).weight(.semibold))
                            .opacity(context.state.isPaused ? 0.55 : 1)
                        Spacer()
                        ActionButtons(context: context)
                    }
                }
            } compactLeading: {
                Image(systemName: context.state.isPaused ? "pause.circle.fill" : "timer")
                    .foregroundStyle(context.attributes.accentColor)
            } compactTrailing: {
                MainTimeView(state: context.state)
                    .font(.system(.caption, design: .monospaced).weight(.medium))
                    .foregroundStyle(context.attributes.accentColor)
                    .opacity(context.state.isPaused ? 0.55 : 1)
                // VERIFY: a live count-up in compactTrailing can reserve extra width; cap it if the island looks wide.
            } minimal: {
                Image(systemName: "timer")
                    .foregroundStyle(context.attributes.accentColor)
            }
            .keylineTint(context.attributes.accentColor)
        }
    }
}
