import SwiftUI
import DesignKit
import NotifyKit

/// Shown before the one-time system prompt. "Not now" never calls the system prompt,
/// so the user can still say yes later. Timings from Tempo's primer: the lines fade in at
/// 320 ms and 480 ms over 240 ms. Reduce motion shows everything at once.
public struct NotificationPrimer: View {
    let title: String
    let message: String
    let onResult: (NotifyPermission?) -> Void   // nil = declined in the primer

    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false
    @State private var busy = false

    public init(title: String, message: String, onResult: @escaping (NotifyPermission?) -> Void) {
        self.title = title; self.message = message; self.onResult = onResult
    }

    /// Only `.notDetermined` should see the primer.
    public static func shouldShow() async -> Bool { await Notify.permission() == .notDetermined }

    public var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "bell")
                .font(.system(size: 38))
                .foregroundStyle(theme.positive)
                .frame(width: 80, height: 80)
                .background(theme.positive.opacity(0.12), in: Circle())
                .scaleEffect(shown ? 1 : 0.4)
                .accessibilityHidden(true)
            Text(title)
                .font(theme.display(size: 32))
                .foregroundStyle(theme.text)
                .multilineTextAlignment(.center)
            Text(message)
                .font(theme.body(size: 16))
                .foregroundStyle(theme.textMuted)
                .multilineTextAlignment(.center)
                .opacity(shown ? 1 : 0).offset(y: shown ? 0 : 8)
                .animation(line(delay: 0.32), value: shown)
            VStack(spacing: 10) {
                Button("Enable reminders") {
                    busy = true
                    Task {
                        let result = await Notify.requestPermission()
                        busy = false
                        onResult(result)
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(busy)
                Button("Not now") { onResult(nil) }
                    .font(theme.body(size: 14).weight(.semibold))
                    .foregroundStyle(theme.textMuted)
                    .frame(minHeight: 44)
                    .disabled(busy)
            }
            .opacity(shown ? 1 : 0).offset(y: shown ? 0 : 8)
            .animation(line(delay: 0.48), value: shown)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.background)
        .onAppear {
            // Reduce motion is read once at open so a late flip cannot replay the entrance (Tempo F-070).
            withAnimation(reduceMotion ? nil : .spring(response: 0.45, dampingFraction: 0.55)) { shown = true }
        }
    }

    private func line(delay: Double) -> Animation? {
        reduceMotion ? nil : .easeOut(duration: 0.24).delay(delay)
    }
}
