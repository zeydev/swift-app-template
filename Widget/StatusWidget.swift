import AppIntents
import SharedStore
import SwiftUI
import UIKit
import WidgetKit

struct StatusEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
    /// Chosen in the widget editor. `placeholder(in:)` has no configuration, so
    /// it draws the default the gallery shows.
    let layout: WidgetLayout
}

/// Reads the snapshot the app wrote into the App Group. A widget has no network
/// access and no shared memory with the app, so the file is the whole bridge.
/// The configuration intent only picks a layout; the data path is unchanged.
struct StatusProvider: AppIntentTimelineProvider {
    private let store = SharedStore(appGroup: Bundle.main.appGroupID)

    func placeholder(in context: Context) -> StatusEntry {
        StatusEntry(date: .now, snapshot: .placeholder, layout: .detailed)
    }

    // VERIFY: AppIntentTimelineProvider resolves `Context` to
    // AppIntentTimelineProviderContext and requires these async signatures.
    func snapshot(for configuration: StatusWidgetIntent, in context: Context) async -> StatusEntry {
        StatusEntry(
            date: .now,
            snapshot: store?.read() ?? .placeholder,
            layout: configuration.layout
        )
    }

    func timeline(for configuration: StatusWidgetIntent, in context: Context) async -> Timeline<StatusEntry> {
        let now = Date.now
        let snapshot = store?.read()
        let entry = StatusEntry(date: now, snapshot: snapshot, layout: configuration.layout)
        let refresh = TimelinePlan.nextRefresh(for: snapshot, now: now)
        return Timeline(entries: [entry], policy: .after(refresh))
    }
}

struct StatusWidget: Widget {
    /// Changing the kind orphans widgets users already placed. Keep it stable.
    private let kind = "StatusWidget"

    var body: some WidgetConfiguration {
        // VERIFY: AppIntentConfiguration(kind:intent:provider:content:) is the
        // iOS 17 replacement for StaticConfiguration. Kind stays "StatusWidget".
        AppIntentConfiguration(
            kind: kind,
            intent: StatusWidgetIntent.self,
            provider: StatusProvider()
        ) { entry in
            StatusWidgetView(entry: entry)
        }
        .configurationDisplayName("Status")
        .description("A quick summary of what the app last published.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

struct StatusWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: StatusEntry

    var body: some View {
        content
            .accessibilityElement(children: .combine)
            .widgetURL(entry.snapshot?.url)
            .containerBackground(for: .widget) {
                family == .accessoryRectangular ? Color.clear : Color(.systemBackground)
            }
    }

    @ViewBuilder private var content: some View {
        if let snapshot = entry.snapshot {
            switch family {
            case .accessoryRectangular: accessory(snapshot)
            case .systemMedium: medium(snapshot)
            default: small(snapshot)
            }
        } else {
            missing
        }
    }

    private func small(_ snapshot: WidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            symbol(snapshot)
            Text(snapshot.title)
                .font(.headline)
                .lineLimit(2)
            if let subtitle = snapshot.subtitle {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Text(snapshot.updatedAt, style: .relative)
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func medium(_ snapshot: WidgetSnapshot) -> some View {
        let rows = visibleRows(snapshot)
        return HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                symbol(snapshot)
                Text(snapshot.title)
                    .font(.headline)
                    .lineLimit(1)
                if let subtitle = snapshot.subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
                Text(snapshot.updatedAt, style: .relative)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if !rows.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(rows) { row in
                        HStack(spacing: 6) {
                            Circle()
                                .fill(tint(snapshot))
                                .frame(width: 5, height: 5)
                            Text(row.title)
                                .font(.caption)
                                .lineLimit(1)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func accessory(_ snapshot: WidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(snapshot.title)
                .font(.headline)
                .lineLimit(1)
            if let subtitle = snapshot.subtitle {
                Text(subtitle)
                    .font(.caption)
                    .lineLimit(1)
            }
            if let row = visibleRows(snapshot).first {
                Text(row.title)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Compact drops the rows and keeps title, subtitle and time. Detailed draws
    /// the first three, which is the cap `WidgetSnapshot` documents.
    private func visibleRows(_ snapshot: WidgetSnapshot) -> [WidgetSnapshot.Row] {
        guard entry.layout == .detailed else { return [] }
        return Array(snapshot.rows.prefix(3))
    }

    private var missing: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: "square.grid.2x2")
                .foregroundStyle(.secondary)
            Text("Open the app")
                .font(.headline)
            Text("This widget fills in after the app publishes its first snapshot.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    @ViewBuilder private func symbol(_ snapshot: WidgetSnapshot) -> some View {
        if let name = snapshot.symbol {
            Image(systemName: name)
                .font(.title3)
                .foregroundStyle(tint(snapshot))
        }
    }

    private func tint(_ snapshot: WidgetSnapshot) -> Color {
        guard let hex = snapshot.accentHex, hex.count == 6, let value = UInt32(hex, radix: 16) else {
            return .accentColor
        }
        return Color(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }
}
