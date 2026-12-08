import Foundation
import MetricKit

/// One MetricKit crash, reduced to three short fields.
///
/// MetricKit hands over the raw payload, including a call stack tree. Nothing
/// from that tree is kept: it is large, and it can name symbols the app should
/// not ship to a third party. Only the exception kind, the signal and the first
/// line of the termination reason leave the device.
public struct CrashReport: Error, Equatable, Sendable {
    public let exceptionType: String
    public let signal: String
    public let terminationReason: String

    public init(exceptionType: String, signal: String, terminationReason: String) {
        self.exceptionType = exceptionType
        self.signal = signal
        self.terminationReason = terminationReason
    }
}

extension CrashReport: LocalizedError {
    /// Used as the non-fatal message. Kept to one line.
    public var errorDescription: String? {
        "Crash \(exceptionType) \(signal) \(terminationReason)"
    }
}

extension CrashReport {
    /// Sent alongside the error so a dashboard does not depend on how the
    /// error is serialized. Fixed keys, short string values, no user data.
    var properties: [String: Any] {
        [
            "crash_exception_type": exceptionType,
            "crash_signal": signal,
            "crash_termination_reason": terminationReason,
        ]
    }
}

/// MetricKit crash reporting.
///
/// ```swift
/// Telemetry.configure(apiKey: posthogKey, host: posthogHost)
/// Telemetry.setConsent(storedChoice)
/// CrashReporter.start()      // after configure, in the same launch
/// ```
///
/// MetricKit collects in the background and delivers on its own queue, usually
/// on a later launch. A crash is impossible to report from the process that
/// crashed, so the first report after a crash always describes a previous run.
///
/// Reporting goes through `Telemetry.capture(error:properties:)`, so the consent
/// gate holds: with consent off nothing leaves the device and the payload is
/// simply dropped.
public enum CrashReporter {
    /// `MXMetricManager` holds subscribers weakly, so this reference is what
    /// keeps the subscriber alive for the life of the process.
    private static let subscriber = CrashSubscriber()

    /// Registers for diagnostics and drains the reports MetricKit retained for
    /// this process. Safe to call more than once per process; registration
    /// happens once.
    public static func start() {
        subscriber.register()
        processPastPayloads()
    }

    /// Reports the diagnostics MetricKit already holds. Does nothing until
    /// `start()` has registered a subscriber.
    public static func processPastPayloads() {
        subscriber.drainPastPayloads()
    }
}

/// The subscriber itself. Owning a lock rather than global mutable state keeps
/// the "at most 5 per launch" counter correct when MetricKit calls back on a
/// background queue while a second payload arrives.
private final class CrashSubscriber: NSObject, MXMetricManagerSubscriber, @unchecked Sendable {
    /// One payload can hold many diagnostics. Five is enough to see a trend and
    /// cheap enough that a crash loop cannot flood the pipeline.
    private static let limitPerLaunch = 5
    /// MetricKit can attach a multi-line VM region block. Keep one short line.
    private static let messageLimit = 120

    private let lock = NSLock()
    private var isRegistered = false
    private var reported = 0

    func register() {
        lock.lock()
        let wasRegistered = isRegistered
        isRegistered = true
        lock.unlock()
        // add() outside the lock: MetricKit may call back before returning.
        guard !wasRegistered else { return }
        MXMetricManager.shared.add(self)
    }

    /// Required by the protocol, unused. Metrics are not shipped.
    func didReceive(_ payloads: [MXMetricPayload]) {}

    /// Drains the diagnostics MetricKit already holds. `pastDiagnosticPayloads`
    /// only fills in after `add(_:)` has run for this process, so this belongs
    /// after `register()`.
    func drainPastPayloads() {
        // VERIFY: MetricKit exposes past reports as the `pastDiagnosticPayloads`
        // property in the iOS 17 SDK; samples that call `processPastPayloads()`
        // on the manager are stale.
        let diagnostics = MXMetricManager.shared.pastDiagnosticPayloads
        guard !diagnostics.isEmpty else { return }
        didReceive(diagnostics)
    }

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        let reports = collect(from: payloads)
        guard !reports.isEmpty else { return }
        // The payload types are not Sendable and stay out of the task. Only the
        // extracted strings cross into the main actor, where Telemetry lives.
        Task { @MainActor in
            for report in reports {
                Telemetry.capture(error: report, properties: report.properties)
            }
        }
    }

    private func collect(from payloads: [MXDiagnosticPayload]) -> [CrashReport] {
        var reports: [CrashReport] = []
        lock.lock()
        defer { lock.unlock() }
        for payload in payloads {
            for diagnostic in payload.crashDiagnostics ?? [] {
                if reported >= Self.limitPerLaunch { return reports }
                reported += 1
                reports.append(Self.report(from: diagnostic))
            }
        }
        return reports
    }

    private static func report(from diagnostic: MXCrashDiagnostic) -> CrashReport {
        // VERIFY: exceptionType and signal are NSNumber? in the iOS 17 SDK.
        CrashReport(
            exceptionType: exceptionName(diagnostic.exceptionType?.intValue),
            signal: signalName(diagnostic.signal?.intValue),
            terminationReason: shortened(diagnostic.terminationReason)
        )
    }

    /// Mach exception numbers. Names come from `mach/exception_types.h`.
    private static func exceptionName(_ code: Int?) -> String {
        guard let code else { return "unknown" }
        let name: String
        switch code {
        case 1: name = "EXC_BAD_ACCESS"
        case 2: name = "EXC_BAD_INSTRUCTION"
        case 3: name = "EXC_ARITHMETIC"
        case 4: name = "EXC_EMULATION"
        case 5: name = "EXC_SOFTWARE"
        case 6: name = "EXC_BREAKPOINT"
        case 10: name = "EXC_CRASH"
        case 11: name = "EXC_RESOURCE"
        case 12: name = "EXC_GUARD"
        default: name = "EXC_OTHER"
        }
        return "\(name)(\(code))"
    }

    /// POSIX signal numbers. Names come from `signal.h`.
    private static func signalName(_ code: Int?) -> String {
        guard let code else { return "unknown" }
        let name: String
        switch code {
        case 4: name = "SIGILL"
        case 5: name = "SIGTRAP"
        case 6: name = "SIGABRT"
        case 8: name = "SIGFPE"
        case 9: name = "SIGKILL"
        case 10: name = "SIGBUS"
        case 11: name = "SIGSEGV"
        default: name = "SIGOTHER"
        }
        return "\(name)(\(code))"
    }

    private static func shortened(_ reason: String?) -> String {
        guard let reason else { return "unknown" }
        let firstLine = reason.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let trimmed = firstLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "unknown" }
        return trimmed.count <= messageLimit ? trimmed : String(trimmed.prefix(messageLimit))
    }
}
