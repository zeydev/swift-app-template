import Foundation
import SwiftUI

/// Writes an export to a real temp file so ShareLink shares a file, not pasted text (Tempo F-077).
public enum DataExport {
    public static func writeJSON<T: Encodable>(_ value: T, name: String) throws -> URL {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try write(encoder.encode(value), name: "\(name).json")
    }

    public static func writeCSV(header: [String], rows: [[String]], name: String) throws -> URL {
        let lines = ([header] + rows).map { $0.map(csvEscape).joined(separator: ",") }
        // BOM and CRLF: without both, Excel on Windows shows mojibake and one row.
        var data = Data([0xEF, 0xBB, 0xBF])
        data.append(Data((lines.joined(separator: "\r\n") + "\r\n").utf8))
        return try write(data, name: "\(name).csv")
    }

    /// Neutralizes spreadsheet formulas, then quotes CSV syntax characters.
    public static func csvEscape(_ value: String) -> String {
        var v = value
        if let first = v.first, "=+-@\t\r\n".contains(first) { v = "'" + v }
        guard v.contains(where: { ",\"\n\r".contains($0) }) else { return v }
        return "\"" + v.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    private static func write(_ data: Data, name: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try data.write(to: url, options: .atomic)
        return url
    }
}

/// Builds the file on tap, then shows a ShareLink for it.
public struct ExportButton: View {
    let title: String
    let make: @Sendable () throws -> URL
    @State private var file: URL?
    @State private var failed = false
    @State private var building = false

    public init(_ title: String, make: @escaping @Sendable () throws -> URL) {
        self.title = title; self.make = make
    }

    public var body: some View {
        if let file {
            ShareLink(item: file) { Label(title, systemImage: "square.and.arrow.up") }
        } else {
            Button {
                Task { await build() }
            } label: {
                if building {
                    HStack { ProgressView(); Text(title) }
                } else {
                    Text(title)
                }
            }
            .disabled(building)
            .alert("Could not create the export file.", isPresented: $failed) { Button("OK", role: .cancel) {} }
        }
    }

    /// Builds the file off the main thread: a large export used to block the UI.
    private func build() async {
        building = true
        // The builder is Sendable, so it can cross into the detached task.
        let url = await Task.detached(priority: .userInitiated) { () -> URL? in
            try? make()
        }.value
        building = false
        if let url { file = url } else { failed = true }
    }
}
