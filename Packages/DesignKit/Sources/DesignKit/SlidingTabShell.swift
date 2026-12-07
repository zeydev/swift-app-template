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
/// Every tab stays mounted, so switching tabs keeps scroll position, text field
/// text and any nested navigation stack. A tab's `@State` survives for the life
/// of the shell.
public struct SlidingTabShell<Content: View>: View {
    private let tabs: [TabItem]
    @Binding private var selection: Int
    private let content: (Int) -> Content

    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Tabs mount on first visit and then stay mounted, so a screen is not built
    /// until the user opens it, and its state survives after that.
    @State private var visited: Set<Int> = []

    public init(tabs: [TabItem], selection: Binding<Int>, @ViewBuilder content: @escaping (Int) -> Content) {
        self.tabs = tabs
        self._selection = selection
        self.content = content
    }

    public var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geo in
                HStack(spacing: 0) {
                    ForEach(Array(tabs.enumerated()), id: \.element.id) { index, _ in
                        Group {
                            if index == current || visited.contains(index) {
                                content(index)
                            } else {
                                Color.clear
                            }
                        }
                        .frame(width: geo.size.width, height: geo.size.height)
                        .accessibilityHidden(index != current)
                    }
                }
                .offset(x: -CGFloat(current) * geo.size.width)
                .animation(Motion.tab(0.28, reduceMotion: reduceMotion), value: current)
                .onChange(of: current) { _, index in visited.insert(index) }
                .onAppear { visited.insert(current) }
            }
            .clipped()
            bar
        }
        .background(theme.background)
    }

    /// Guards the controller against an out-of-range selection.
    private var current: Int {
        guard !tabs.isEmpty else { return 0 }
        return min(max(selection, 0), tabs.count - 1)
    }

    private var bar: some View {
        HStack {
            ForEach(Array(tabs.enumerated()), id: \.element.id) { index, tab in
                let selected = index == current
                Button { select(index) } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab.systemImage)
                            .font(.system(size: 20, weight: .medium))
                            .offset(y: selected ? -2 : 0)
                            .accessibilityHidden(true)
                        Text(tab.title).font(theme.body(size: 11).weight(.medium))
                    }
                    .foregroundStyle(selected ? theme.accent : theme.textMuted)
                    .frame(maxWidth: .infinity, minHeight: 49)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressButtonStyle())
                .accessibilityLabel(tab.title)
                .accessibilityValue("\(index + 1) of \(tabs.count)")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.top, 6)
        .background(theme.surface.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { theme.rule.frame(height: 1.0 / 3.0) }
        .animation(Motion.out(Motion.Duration.fast, reduceMotion: reduceMotion), value: current)
    }

    private func select(_ index: Int) {
        guard index != selection else { return }
        withAnimation(Motion.tab(0.28, reduceMotion: reduceMotion)) { selection = index }
    }
}
