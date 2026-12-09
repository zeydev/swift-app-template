import DesignKit
import ShellKit
import SwiftUI
import TelemetryKit

/// The first screen a new user sees. Three pages and a consent gate, then the app.
///
/// The gate is deliberately last: the user sees what the app does before being
/// asked to agree to anything, and "Skip tour" jumps straight to it rather than
/// bypassing consent.
struct OnboardingScreen: View {
    let privacyURL: URL?
    let termsURL: URL?
    let onFinished: () -> Void

    @Environment(\.theme) private var theme
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @AppStorage("analyticsConsent") private var analyticsConsent = false
    @State private var step = 0
    @State private var accepted = false

    private let gate = ConsentGate()
    private let pageCount = 3

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $step) {
                welcome.tag(0)
                benefits.tag(1)
                consent.tag(2)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))

            footer
        }
        .background(theme.background.ignoresSafeArea())
        .accessibilityElement(children: .contain)
    }

    // MARK: Pages

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 20) {
            Spacer(minLength: 24)
            Image(systemName: "square.stack.3d.up.fill")
                .font(.system(size: 56))
                .foregroundStyle(theme.accent)
                .accessibilityHidden(true)
            Text("Start with the hard part done.")
                .font(theme.display(size: 32))
                .foregroundStyle(theme.text)
            Text("Accounts, sync, subscriptions and a widget are already wired. Build the part only your app has.")
                .font(theme.body(size: 16))
                .foregroundStyle(theme.textMuted)
            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(28)
    }

    private var benefits: some View {
        VStack(alignment: .leading, spacing: 20) {
            Spacer(minLength: 24)
            Text("What is already here")
                .font(theme.display(size: 28))
                .foregroundStyle(theme.text)
            benefit("arrow.triangle.2.circlepath", "Sync that survives offline",
                    "Edits save on the device first, then reconcile with the server.")
            benefit("person.crop.circle.badge.checkmark", "One account everywhere",
                    "Email and Apple sign-in, with a delete path that actually deletes.")
            benefit("square.grid.2x2", "A widget that stays current",
                    "The app publishes a snapshot and the widget renders it.")
            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(28)
    }

    private var consent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Before you start")
                    .font(theme.display(size: 28))
                    .foregroundStyle(theme.text)
                Text("Two choices. Both can be changed later in Settings.")
                    .font(theme.body(size: 15))
                    .foregroundStyle(theme.textMuted)

                Toggle(isOn: $accepted) {
                    Text("I agree to the Terms and Privacy Policy.")
                        .font(theme.body(size: 15))
                        .foregroundStyle(theme.text)
                }
                .tint(theme.accent)

                HStack(spacing: 16) {
                    if let termsURL {
                        Button("Terms") { openURL(termsURL) }
                    }
                    if let privacyURL {
                        Button("Privacy") { openURL(privacyURL) }
                    }
                }
                .font(theme.body(size: 14).weight(.semibold))
                .foregroundStyle(theme.accent)
                .frame(minHeight: 32)

                Divider().overlay(theme.rule)

                Toggle(isOn: $analyticsConsent) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Share anonymous usage analytics")
                            .font(theme.body(size: 15))
                            .foregroundStyle(theme.text)
                        Text("Off by default. No content, no email, no advertising identifier.")
                            .font(theme.body(size: 12))
                            .foregroundStyle(theme.textMuted)
                    }
                }
                .tint(theme.accent)
            }
            .padding(28)
        }
    }

    // MARK: Footer

    private var footer: some View {
        VStack(spacing: 14) {
            HStack(spacing: 6) {
                ForEach(0..<pageCount, id: \.self) { index in
                    Capsule()
                        .fill(index == step ? theme.accent : theme.rule)
                        .frame(width: index == step ? 18 : 6, height: 6)
                }
            }
            .accessibilityHidden(true)

            if step < 2 {
                HStack(spacing: 12) {
                    Button("Skip tour") { go(to: 2) }
                        .font(theme.body(size: 14).weight(.semibold))
                        .foregroundStyle(theme.textMuted)
                        .frame(minHeight: 44)
                    Spacer()
                    Button("Continue") { go(to: step + 1) }
                        .buttonStyle(PrimaryButtonStyle())
                }
            } else {
                HStack(spacing: 12) {
                    Button("Back") { go(to: 1) }
                        .font(theme.body(size: 14).weight(.semibold))
                        .foregroundStyle(theme.textMuted)
                        .frame(minHeight: 44)
                    Spacer()
                    Button("Get started") {
                        gate.accept()
                        // The analytics choice only takes effect once the legal
                        // gate is accepted.
                        Telemetry.setConsent(analyticsConsent)
                        onFinished()
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!accepted)
                }
            }
        }
        .padding(.horizontal, 28)
        .padding(.bottom, 20)
    }

    private func go(to next: Int) {
        let target = min(max(next, 0), pageCount - 1)
        if reduceMotion {
            step = target
        } else {
            withAnimation(.easeInOut(duration: 0.22)) { step = target }
        }
    }

    private func benefit(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(theme.accent)
                .frame(width: 28, alignment: .center)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(theme.body(size: 16).weight(.semibold)).foregroundStyle(theme.text)
                Text(detail).font(theme.body(size: 13)).foregroundStyle(theme.textMuted)
            }
        }
    }
}
