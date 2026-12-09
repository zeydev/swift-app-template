import LocalAuthentication
import SwiftUI
import DesignKit

/// The biometry this device can evaluate. `.none` covers no hardware, no
/// enrolment, and a policy that forbids it.
public enum BiometryKind: Sendable {
    case faceID
    case touchID
    case opticID
    case none

    public var displayName: String {
        switch self {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        case .opticID: return "Optic ID"
        case .none: return "None"
        }
    }
}

/// Why an unlock attempt ended. `authenticate()` collapses this to a Bool; the
/// gate keeps the detail so it can show one line that matches the actual cause.
public enum BiometricOutcome: Sendable, Equatable {
    case success
    case cancelled
    case unavailable
    case notEnrolled
    case lockedOut
    case failed

    /// Nil means show nothing: success needs no line, and a deliberate cancel
    /// does not deserve an error.
    public var message: String? {
        switch self {
        case .success, .cancelled: return nil
        case .unavailable: return "No biometrics are set up on this device."
        case .notEnrolled: return "Add Face ID or Touch ID in Settings, then try again."
        case .lockedOut: return "Too many attempts. Unlock with your passcode, then try again."
        case .failed: return "Could not verify. Try again."
        }
    }
}

/// Biometric check for one gate. The struct is stateless: each call makes its own
/// `LAContext`, so a locked-out context from a failed attempt cannot block the next.
public struct BiometricLock: Sendable {
    public let reason: String

    public init(reason: String) {
        self.reason = reason
    }

    /// Biometry available right now. `biometryType` is only valid after a
    /// successful `canEvaluatePolicy`, so both live in one call.
    public var available: BiometryKind {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            return .none
        }
        switch context.biometryType {
        case .faceID: return .faceID
        case .touchID: return .touchID
        case .opticID: return .opticID
        case .none: return .none
        @unknown default: return .none
        }
    }

    public func authenticate() async -> Bool {
        let outcome = await evaluate()
        return outcome == .success
    }

    /// The detailed result. Biometrics first. On lockout or when the user asks
    /// for the fallback, retry with `.deviceOwnerAuthentication`, which shows
    /// the passcode field. Without that second step a locked-out user has no
    /// path back into the app while the toggle stays on.
    public func evaluate() async -> BiometricOutcome {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            guard let error else { return .unavailable }
            let outcome = Self.outcome(for: error, fallback: .unavailable)
            // Lockout means biometry is temporarily refused, not gone. The
            // passcode policy is the way out the lockout message promises.
            if outcome == .lockedOut { return await evaluateWithPasscode() }
            return outcome
        }
        do {
            _ = try await context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics,
                                                 localizedReason: reason)
            return .success
        } catch {
            let outcome = Self.outcome(for: error, fallback: .failed)
            if outcome == .lockedOut || outcome == .cancelled, Self.isFallbackRequest(error) {
                return await evaluateWithPasscode()
            }
            return outcome
        }
    }

    /// Passcode (or biometrics again, if the system prefers) via the combined
    /// policy. A fresh context, so a locked-out biometry context cannot block it.
    private func evaluateWithPasscode() async -> BiometricOutcome {
        let context = LAContext()
        context.localizedFallbackTitle = "Use passcode"
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            return .unavailable
        }
        do {
            _ = try await context.evaluatePolicy(.deviceOwnerAuthentication,
                                                 localizedReason: reason)
            return .success
        } catch {
            return Self.outcome(for: error, fallback: .failed)
        }
    }

    private static func isFallbackRequest(_ error: Error) -> Bool {
        (error as? LAError)?.code == .userFallback
    }

    // LAError imports as a bridged struct on iOS 17, so the reasons live on
    // `LAError.Code`.
    private static func outcome(for error: Error, fallback: BiometricOutcome) -> BiometricOutcome {
        guard let laError = error as? LAError else { return fallback }
        switch laError.code {
        case .biometryNotAvailable: return .unavailable
        case .biometryNotEnrolled: return .notEnrolled
        case .biometryLockout: return .lockedOut
        case .passcodeNotSet: return .unavailable
        // Every cancel reason is a choice, not a failure: no error line, and the
        // gate stays locked with the Unlock button still available.
        case .userCancel, .appCancel, .systemCancel, .userFallback: return .cancelled
        default: return .failed
        }
    }
}

/// Shows the content after a successful unlock. Prompts once when it appears; a
/// cancel or failure leaves the lock screen and its Unlock button.
public struct BiometricGate<Content: View>: View {
    private let lock: BiometricLock
    private let content: () -> Content

    @Environment(\.theme) private var theme
    @Environment(\.scenePhase) private var scenePhase
    @State private var unlocked = false
    @State private var busy = false
    @State private var failure: BiometricOutcome?
    @State private var needsUnlock = false

    public init(reason: String, @ViewBuilder content: @escaping () -> Content) {
        self.lock = BiometricLock(reason: reason)
        self.content = content
    }

    public var body: some View {
        Group {
            if unlocked {
                content()
            } else {
                lockScreen
            }
        }
        .overlay {
            // Cover the content as soon as the app leaves the foreground, so the
            // app switcher snapshot does not show it.
            if scenePhase != .active {
                theme.background.ignoresSafeArea()
            }
        }
        .task { @MainActor in
            // Biometry can disappear after the toggle is set, for example when
            // Face ID is removed. Opening beats a lock screen with no way out.
            if case .none = lock.available {
                unlocked = true
                return
            }
            // One prompt per appearance. The guard also covers a task that is
            // re-run while the first prompt is still open.
            guard !unlocked, !busy else { return }
            await unlock()
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background:
                unlocked = false
                failure = nil
                needsUnlock = true
            case .active:
                // Re-check availability after time away, before prompting.
                if case .none = lock.available {
                    unlocked = true
                    needsUnlock = false
                    return
                }
                // Prompt once on the return from the background, not on every
                // inactive/active pair caused by a system prompt.
                guard needsUnlock, !unlocked, !busy else { return }
                needsUnlock = false
                Task { @MainActor in await unlock() }
            default:
                break
            }
        }
    }

    private var lockScreen: some View {
        let availability = lock.available
        return ScrollView {
            VStack(spacing: 20) {
                Image(systemName: availability.systemImage)
                    .font(.system(size: 38))
                    .foregroundStyle(theme.accent)
                    .frame(width: 92, height: 92)
                    .background(theme.accent.opacity(0.12), in: Circle())
                    .accessibilityHidden(true)
                Text("Locked")
                    .font(theme.display(size: 30))
                    .foregroundStyle(theme.text)
                    .multilineTextAlignment(.center)
                Text(subtitle(for: availability))
                    .font(theme.body(size: 16))
                    .foregroundStyle(theme.textMuted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                if let failure, let message = failure.message {
                    Text(message)
                        .font(theme.body(size: 15))
                        .foregroundStyle(theme.danger)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                VStack(spacing: 10) {
                    Button("Unlock") { Task { @MainActor in await unlock() } }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(busy)
                    if busy {
                        ProgressView()
                    }
                }
                .padding(.top, 8)
            }
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .background(theme.background)
    }

    private func subtitle(for availability: BiometryKind) -> String {
        if case .none = availability { return "Unlock to continue." }
        return "Unlock with \(availability.displayName) to continue."
    }

    @MainActor
    private func unlock() async {
        guard !busy, !unlocked else { return }
        busy = true
        let outcome = await lock.evaluate()
        busy = false
        switch outcome {
        case .success:
            failure = nil
            unlocked = true
        case .cancelled:
            failure = nil
        default:
            failure = outcome
        }
    }
}

private extension BiometryKind {
    var systemImage: String {
        switch self {
        case .faceID: return "faceid"
        case .touchID: return "touchid"
        case .opticID: return "eye"
        case .none: return "lock"
        }
    }
}
