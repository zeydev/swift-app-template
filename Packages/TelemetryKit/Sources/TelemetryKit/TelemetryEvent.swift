/// A property value the allowlist accepts. No free-form `Any`, no nested objects.
public enum TelemetryValue: Equatable, Sendable {
    case string(String), int(Int), bool(Bool)

    var raw: Any {
        switch self {
        case .string(let v): return v
        case .int(let v): return v
        case .bool(let v): return v
        }
    }
}

/// The app defines one enum that conforms. Each case maps to a fixed name and a
/// fixed set of properties, so the allowlist exists by construction.
///
/// ```swift
/// enum AppEvent: TelemetryEvent {
///     case repCompleted(minutes: Int)
///     var name: String { switch self { case .repCompleted: "rep_completed" } }
///     var properties: [String: TelemetryValue] {
///         switch self { case .repCompleted(let m): ["minutes": .int(m)] }
///     }
/// }
/// ```
public protocol TelemetryEvent: Sendable {
    var name: String { get }
    var properties: [String: TelemetryValue] { get }
}

public extension TelemetryEvent {
    var properties: [String: TelemetryValue] { [:] }
}
