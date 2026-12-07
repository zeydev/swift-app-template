import SwiftUI
import UIKit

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

public extension Theme {
    /// Scales a point size with the user's text size setting. Use it from
    /// `display(size:)` and `body(size:)` so a custom theme also scales.
    /// Without this, every font is fixed and the app ignores Dynamic Type.
    func scaled(_ size: CGFloat, _ style: UIFont.TextStyle,
                weight: Font.Weight = .regular, design: Font.Design = .default) -> Font {
        .system(size: UIFontMetrics(forTextStyle: style).scaledValue(for: size), weight: weight, design: design)
    }
}

/// The default palette: warm paper, dark ink, one ember accent. Light only, so
/// `TemplateApp` pins the color scheme. Supply your own `Theme` for anything else.
/// `positive` and `warning` are darkened for text use: the lighter originals were
/// 3.76:1 and 3.45:1 on `background`, under the 4.5:1 AA floor.
public struct DefaultTheme: Theme {
    public init() {}
    public var background: Color { Color(hex: 0xF8F2E6) }
    public var surface: Color { Color(hex: 0xFDF8F0) }
    public var text: Color { Color(hex: 0x1E1714) }
    public var textMuted: Color { Color(hex: 0x6F6860) }   // 4.92:1 on background
    public var rule: Color { Color(hex: 0xDDD4C4) }
    public var accent: Color { Color(hex: 0xA33028) }
    public var positive: Color { Color(hex: 0x4A7156) }    // 5.0:1 on background
    public var warning: Color { Color(hex: 0x855F38) }     // 5.1:1 on background
    public var danger: Color { Color(hex: 0xC2380A) }
    public func display(size: CGFloat) -> Font {
        scaled(size, .title2, weight: .medium, design: .serif)
    }
    public func body(size: CGFloat) -> Font {
        scaled(size, .body)
    }
}

public extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

private struct ThemeKey: EnvironmentKey {
    static let defaultValue: any Theme = DefaultTheme()
}

public extension EnvironmentValues {
    var theme: any Theme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}
