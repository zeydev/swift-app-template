import SwiftUI

public protocol Theme: Sendable {
    var background: Color { get }
    var surface: Color { get }
    var text: Color { get }
    var textMuted: Color { get }
    var rule: Color { get }
    var accent: Color { get }
    var positive: Color { get }
    var warning: Color { get }
    var danger: Color { get }
    func display(size: CGFloat) -> Font
    func body(size: CGFloat) -> Font
}

/// Tempo palette (tempo/mobile/src/shared/lib/colors.ts). Light only, like Tempo.
public struct TempoTheme: Theme {
    public init() {}
    public var background: Color { Color(hex: 0xF8F2E6) }  // paper
    public var surface: Color { Color(hex: 0xFDF8F0) }     // paper-lift
    public var text: Color { Color(hex: 0x1E1714) }        // ink
    public var textMuted: Color { Color(hex: 0x6F6860) }   // ink-soft-strong, 4.92:1 on paper
    public var rule: Color { Color(hex: 0xDDD4C4) }
    public var accent: Color { Color(hex: 0xA33028) }      // ember
    public var positive: Color { Color(hex: 0x5C8567) }    // sage
    public var warning: Color { Color(hex: 0xA37A4F) }     // clay
    public var danger: Color { Color(hex: 0xC2380A) }      // rust
    public func display(size: CGFloat) -> Font { .system(size: size, weight: .medium, design: .serif) }
    public func body(size: CGFloat) -> Font { .system(size: size) }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

private struct ThemeKey: EnvironmentKey {
    static let defaultValue: any Theme = TempoTheme()
}

public extension EnvironmentValues {
    var theme: any Theme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}
