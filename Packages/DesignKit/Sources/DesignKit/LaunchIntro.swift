import SwiftUI

/// Wordmark intro that hands off from the launch screen into the app.
/// The logo starts at `nativeSize` (must equal the launch screen image size so the
/// hand-off has no jump), shrinks into the header lockup while the wordmark reveals,
/// then fades out once `isReady` (or after a 5s cap) and calls `onFinished`.
public struct LaunchIntro<Logo: View>: View {
    private let logo: Logo
    private let wordmark: String
    private let isReady: Bool
    private let nativeSize: CGFloat
    private let onFinished: () -> Void

    private let finalSize: CGFloat = 36
    private let finalBox: CGFloat = 68
    private let revealDelay: Double = 0.4
    private let revealDuration: Double = 0.55
    private let maxWait: Double = 5

    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var collapsed = false
    @State private var introDone = false
    @State private var capReached = false
    @State private var fading = false
    @State private var wordmarkWidth: CGFloat = 0

    public init(
        wordmark: String,
        isReady: Bool,
        nativeSize: CGFloat = 140,
        onFinished: @escaping () -> Void,
        @ViewBuilder logo: () -> Logo
    ) {
        self.logo = logo()
        self.wordmark = wordmark
        self.isReady = isReady
        self.nativeSize = nativeSize
        self.onFinished = onFinished
    }

    public var body: some View {
        HStack(spacing: 0) {
            logo
                .frame(width: nativeSize, height: nativeSize)
                .scaleEffect(collapsed ? finalSize / nativeSize : 1)
                .frame(width: collapsed ? finalBox : nativeSize, height: collapsed ? finalBox : nativeSize)
            Text(wordmark)
                .font(theme.display(size: 24))
                .foregroundStyle(theme.text)
                .lineLimit(1)
                .fixedSize()
                // VERIFY: onGeometryChange is documented as back-deployed to iOS 16; confirm on the iOS 17 SDK.
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { wordmarkWidth = $0 }
                .frame(width: collapsed ? wordmarkWidth : 0, alignment: .leading)
                .clipped()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.background)
        .opacity(fading ? 0 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(wordmark)
        .task { await runIntro() }
        .task {
            try? await Task.sleep(for: .seconds(maxWait))
            capReached = true
        }
        // A reduce-motion flip mid-animation must still finish the intro, never skip it.
        .onChange(of: reduceMotion) { _, on in if on { finishIntro() } }
        .task(id: shouldFade) {
            guard shouldFade, !fading else { return }
            withAnimation(Motion.out(Motion.Duration.standard, reduceMotion: reduceMotion)) { fading = true }
            if !reduceMotion { try? await Task.sleep(for: .seconds(Motion.Duration.standard)) }
            onFinished()
        }
    }

    private var shouldFade: Bool { introDone && (isReady || capReached) }

    private func runIntro() async {
        if reduceMotion { return finishIntro() }
        try? await Task.sleep(for: .seconds(revealDelay))
        guard !introDone else { return }
        withAnimation(Motion.out(revealDuration, reduceMotion: false)) { collapsed = true }
        try? await Task.sleep(for: .seconds(revealDuration))
        finishIntro()
    }

    /// Idempotent: whichever path gets here first ends the intro; later calls do nothing.
    private func finishIntro() {
        guard !introDone else { return }
        if reduceMotion {
            var t = Transaction()
            t.disablesAnimations = true
            withTransaction(t) { collapsed = true }
        } else {
            collapsed = true
        }
        introDone = true
    }
}
