import Foundation

/// One screenful of data for a home screen widget. The app builds it, `SharedStore`
/// writes it, and the widget extension renders it.
///
/// Keep it small. A widget gets a few hundred milliseconds and a tight memory
/// budget, so send display strings, not the model layer.
public struct WidgetSnapshot: Codable, Equatable, Sendable {
    /// One line in a list-style widget. A family with no room ignores the extras.
    public struct Row: Codable, Equatable, Sendable, Identifiable {
        public var id: String
        public var title: String
        public var detail: String?

        public init(id: String, title: String, detail: String? = nil) {
            self.id = id
            self.title = title
            self.detail = detail
        }
    }

    public var title: String
    public var subtitle: String?
    public var caption: String?
    /// SF Symbol name, for example `books.vertical`. Nil hides the symbol.
    public var symbol: String?
    /// Six hex digits without `#`, for example `A33028`. Nil uses the system tint.
    public var accentHex: String?
    /// Opened when the widget is tapped. Nil makes the widget inert.
    public var url: URL?
    /// At most three rows are drawn. The widget ignores the rest.
    public var rows: [Row]
    public var updatedAt: Date
    /// When the widget should re-read the file. Nil uses the default interval.
    /// The app also reloads timelines on every write, so this only covers the
    /// gap while the app is not running.
    public var staleAfter: Date?

    public init(
        title: String,
        subtitle: String? = nil,
        caption: String? = nil,
        symbol: String? = nil,
        accentHex: String? = nil,
        url: URL? = nil,
        rows: [Row] = [],
        updatedAt: Date = .now,
        staleAfter: Date? = nil
    ) {
        self.title = title
        self.subtitle = subtitle
        self.caption = caption
        self.symbol = symbol
        self.accentHex = accentHex
        self.url = url
        self.rows = rows
        self.updatedAt = updatedAt
        self.staleAfter = staleAfter
    }

    /// What the widget gallery shows before the app has published anything.
    public static let placeholder = WidgetSnapshot(
        title: "Status",
        subtitle: "Everything at a glance",
        symbol: "square.grid.2x2",
        rows: [
            Row(id: "one", title: "First item"),
            Row(id: "two", title: "Second item"),
        ],
        updatedAt: .now
    )
}
