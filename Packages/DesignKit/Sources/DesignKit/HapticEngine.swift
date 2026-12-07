import AVFoundation
import CoreHaptics
import UIKit

/// A haptic pattern made of transient taps. Add app presets in an extension:
/// `extension HapticPattern { static let ping = HapticPattern([.init(0.5, 0.5, at: 0)]) }`
public struct HapticPattern: Sendable {
    public struct Event: Sendable {
        public let intensity: Float
        public let sharpness: Float
        public let time: TimeInterval
        public init(_ intensity: Float, _ sharpness: Float, at time: TimeInterval) {
            self.intensity = intensity
            self.sharpness = sharpness
            self.time = time
        }
    }

    public let events: [Event]
    public init(_ events: [Event]) { self.events = events }

    /// Light single tap, for a press or a small step.
    public static let tap = HapticPattern([.init(0.4, 0.6, at: 0)])
    /// Double pulse, for a warning or a nudge.
    public static let double = HapticPattern([.init(0.6, 0.5, at: 0), .init(0.75, 0.5, at: 0.15)])
    /// Rising trio, for a completed hold or a build.
    public static let rising = HapticPattern([
        .init(0.4, 0.4, at: 0), .init(0.62, 0.55, at: 0.1), .init(0.85, 0.7, at: 0.22),
    ])
    /// Heavy single, for a finished action.
    public static let heavy = HapticPattern([.init(1.0, 0.7, at: 0)])
    /// Escalating build then a heavy hit, for a reward.
    public static let build = HapticPattern([
        .init(0.35, 0.3, at: 0), .init(0.55, 0.4, at: 0.1),
        .init(0.75, 0.55, at: 0.22), .init(1.0, 0.8, at: 0.38),
    ])
}

/// Core Haptics player with a per-second budget and an impact fallback.
// VERIFY: `@unchecked Sendable` is sound because stateLock guards the budget and player.
// If strict concurrency complains about the handlers, mark them `@Sendable`.
public final class HapticEngine: @unchecked Sendable {
    public static let shared = HapticEngine()

    private var engine: CHHapticEngine?
    private var activePlayer: CHHapticPatternPlayer?
    private var supportsHaptics = false

    // Core Haptics stops the engine on audio interruption, media-services reset,
    // or when the system reclaims the hardware. stoppedHandler restarts it, but an
    // engine that stops again the moment it starts would restart forever, so
    // attempts are budgeted: a fresh budget per play() call, at most
    // maxRestartAttempts consecutive retries. stateLock guards the budget and the
    // player because the stop callback arrives on a Core Haptics queue.
    private let stateLock = NSLock()
    private var restartAttempts = 0
    private static let maxRestartAttempts = 3
    private static let restartDelay: TimeInterval = 0.25

    private init() { boot() }

    /// Plays the pattern. Falls back to UIImpactFeedbackGenerator without Core Haptics hardware.
    @discardableResult
    public func play(_ pattern: HapticPattern) -> Bool {
        guard supportsHaptics else {
            fallback(pattern)
            return false
        }
        if fire(pattern.events.map(transient)) { return true }
        // Core Haptics exists but this play failed, for example because the engine
        // stopped between calls. Degrade to a plain impact instead of silence.
        fallback(pattern)
        return false
    }

    private func fallback(_ pattern: HapticPattern) {
        let strongest = pattern.events.map(\.intensity).max() ?? 0
        DispatchQueue.main.async {
            // ponytail: one impact at the strongest intensity, not a replay of the pattern timing.
            UIImpactFeedbackGenerator(style: strongest >= 0.9 ? .heavy : .light)
                .impactOccurred(intensity: CGFloat(strongest))
        }
    }

    private func boot() {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        // A haptic tap must not stop the user's music. Without a category the app
        // inherits soloAmbient, and the first haptic interrupts whatever is
        // playing. `.ambient` with mixing keeps other audio going. If this app
        // plays its own audio, use `.playback` with the same option.
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
        try? session.setActive(true)
        supportsHaptics = true
        do {
            let e = try CHHapticEngine()
            e.resetHandler = { [weak self] in
                // Media services reset. The engine object is still valid; the old player is dead.
                self?.clearPlayer()
                try? self?.engine?.start()
            }
            e.stoppedHandler = { [weak self] _ in
                self?.scheduleRestart()
            }
            try e.start()
            engine = e
        } catch {
            supportsHaptics = false
        }
    }

    private func clearPlayer() {
        stateLock.lock()
        activePlayer = nil
        stateLock.unlock()
    }

    private func resetRestartBudget() {
        stateLock.lock()
        restartAttempts = 0
        stateLock.unlock()
    }

    // Restarts a stopped engine after a short delay so an interrupted audio
    // session has settled. Gives up once the budget is spent; the next play()
    // resets the budget and tries again.
    private func scheduleRestart() {
        clearPlayer()
        stateLock.lock()
        let attempt = restartAttempts
        restartAttempts += 1
        stateLock.unlock()
        guard attempt < Self.maxRestartAttempts else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.restartDelay) { [weak self] in
            guard let self, self.supportsHaptics, let engine = self.engine else { return }
            try? engine.start()
        }
    }

    private func transient(_ event: HapticPattern.Event) -> CHHapticEvent {
        CHHapticEvent(
            eventType: .hapticTransient,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: event.intensity),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: event.sharpness),
            ],
            relativeTime: event.time
        )
    }

    private func fire(_ events: [CHHapticEvent]) -> Bool {
        guard supportsHaptics, let engine else { return false }
        // Each play() is an explicit user moment, so it gets a fresh restart budget.
        resetRestartBudget()
        stateLock.lock()
        let player = activePlayer
        stateLock.unlock()
        try? player?.stop(atTime: CHHapticTimeImmediate)
        do {
            let pattern = try CHHapticPattern(events: events, parameters: [])
            let nextPlayer = try engine.makePlayer(with: pattern)
            try nextPlayer.start(atTime: CHHapticTimeImmediate)
            stateLock.lock()
            activePlayer = nextPlayer
            stateLock.unlock()
            return true
        } catch {
            clearPlayer()
            // The engine may have stopped without the callback landing (app suspended).
            // Recover for the next play instead of leaving haptics dead until relaunch.
            scheduleRestart()
            return false
        }
    }
}
