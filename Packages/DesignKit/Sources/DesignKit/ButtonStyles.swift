import SwiftUI

/// Sinks 2pt and dims to 0.82 on press. No scale: scaling blurs text.
/// 80ms in, 200ms out, instant under reduce motion.
struct PressEffect: ViewModifier {
    let isPressed: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(isPressed ? Motion.pressOpacity : 1)
            .offset(y: isPressed ? Motion.sinkDepth : 0)
            .animation(
                Motion.out(isPressed ? Motion.Duration.press : 0.2, reduceMotion: reduceMotion),
                value: isPressed
            )
    }
}

public struct PressButtonStyle: ButtonStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(PressEffect(isPressed: configuration.isPressed))
    }
}

public struct PrimaryButtonStyle: ButtonStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View {
        Styled(configuration: configuration)
    }

    private struct Styled: View {
        let configuration: Configuration
        @Environment(\.theme) private var theme

        var body: some View {
            configuration.label
                .font(theme.body(size: 17).weight(.semibold))
                .foregroundStyle(theme.background)
                .frame(maxWidth: .infinity, minHeight: 56)
                .background(theme.accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .contentShape(Rectangle())
                .modifier(PressEffect(isPressed: configuration.isPressed))
        }
    }
}

public struct SecondaryButtonStyle: ButtonStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View {
        Styled(configuration: configuration)
    }

    private struct Styled: View {
        let configuration: Configuration
        @Environment(\.theme) private var theme

        var body: some View {
            configuration.label
                .font(theme.body(size: 17).weight(.medium))
                .foregroundStyle(theme.text)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(theme.rule))
                .contentShape(Rectangle())
                .modifier(PressEffect(isPressed: configuration.isPressed))
        }
    }
}
