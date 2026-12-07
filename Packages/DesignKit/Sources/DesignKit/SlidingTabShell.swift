import SwiftUI

public struct TabItem: Identifiable, Sendable {
    public let title: String
    public let systemImage: String
    public var id: String { title }
    public init(_ title: String, systemImage: String) {
        self.title = title
        self.systemImage = systemImage
    }
}

/// Shows one tab's content with a directional slide and a custom bottom bar.
/// Forward (higher index) enters from trailing, back from leading; the old tab fades out.
public struct SlidingTabShell<Content: View>: View {
    private let tabs: [TabItem]
    @Binding private var selection: Int
    private let content: (Int) -> Content

    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    // ponytail: direction is set by bar taps only. Programmatic `selection` changes
    // reuse the last direction; track the previous index if that matters.
    @State private var forward = true

    public init(tabs: [TabItem], selection: Binding<Int>, @ViewBuilder content: @escaping (Int) -> Content) {
        self.tabs = tabs
        self._selection = selection
        self.content = content
    }

    public var body: some View {
        VStack(spacing: 0) {
            ZStack {
                content(selection)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .id(selection)
                    .transition(transition)
            }
            .clipped()
            bar
        }
        .background(theme.background)
    }

    private var transition: AnyTransition {
        if reduceMotion { return .identity }
        // VERIFY: per-side AnyTransition.animation should override the outer withAnimation.
        // If the removal fade runs at 0.28s on device, that override did not apply.
        return .asymmetric(
            insertion: .move(edge: forward ? .trailing : .leading)
                .animation(Motion.tab(0.28, reduceMotion: false)),
            removal: .opacity.animation(.easeOut(duration: 0.13))
        )
    }

    private var bar: some View {
        HStack {
            ForEach(Array(tabs.enumerated()), id: \.element.id) { index, tab in
                let selected = index == selection
                Button { select(index) } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab.systemImage)
                            .font(.system(size: 20, weight: .medium))
                            .offset(y: selected ? -2 : 0)
                        Text(tab.title).font(theme.body(size: 11).weight(.medium))
                    }
                    .foregroundStyle(selected ? theme.accent : theme.textMuted)
                    .frame(maxWidth: .infinity, minHeight: 49)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressButtonStyle())
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.top, 6)
        .background(theme.surface.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { theme.rule.frame(height: 1.0 / 3.0) }
        .animation(Motion.out(Motion.Duration.fast, reduceMotion: reduceMotion), value: selection)
    }

    private func select(_ index: Int) {
        guard index != selection else { return }
        forward = index > selection
        withAnimation(Motion.tab(0.28, reduceMotion: reduceMotion)) { selection = index }
    }
}
