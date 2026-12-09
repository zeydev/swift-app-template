import Foundation

public enum SharedStoreError: Error, Equatable {
    case missingAppGroup
    case writeFailed
}

/// A JSON file inside the App Group container. The app writes it and the widget
/// extension reads it.
///
/// A file rather than `UserDefaults(suiteName:)` because the two processes must
/// agree immediately: a widget reload can run before UserDefaults finishes its
/// cross-process sync. An atomic file write is visible to the reader as soon as
/// the rename lands.
public struct SharedStore: Sendable {
    public static let fileName = "widget-snapshot.json"

    public let directory: URL

    /// Tests and previews pass a temporary directory. Use `init(appGroup:)`
    /// everywhere else.
    public init(directory: URL) {
        self.directory = directory
    }

    /// Nil when the App Group is absent from the entitlement or the Info.plist.
    /// A nil store is a setup error, not a runtime one, so callers surface it in
    /// debug instead of shipping a widget that never updates.
    public init?(appGroup: String?) {
        guard let appGroup, !appGroup.isEmpty,
              let container = FileManager.default.containerURL(
                forSecurityApplicationGroupIdentifier: appGroup
              )
        else { return nil }
        self.init(directory: container)
    }

    public var fileURL: URL {
        directory.appending(path: Self.fileName)
    }

    /// Nil for a missing file, a corrupt file, or a file written by a newer schema.
    /// A widget must render something rather than crash, so a decode failure reads
    /// as "no data" and the widget shows its placeholder state.
    public func read() -> WidgetSnapshot? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(WidgetSnapshot.self, from: data)
    }

    public func write(_ snapshot: WidgetSnapshot) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try encoder.encode(snapshot).write(
                to: fileURL,
                options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
            )
        } catch {
            throw SharedStoreError.writeFailed
        }
    }

    public func clear() {
        try? FileManager.default.removeItem(at: fileURL)
    }
}
