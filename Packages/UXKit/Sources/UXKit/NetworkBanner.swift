import Foundation
import Network
import Observation
import SwiftUI
import DesignKit

/// Reachability from `NWPathMonitor`. `isOnline` starts true so a banner does not
/// flash before the first path update lands.
@MainActor @Observable
public final class NetworkMonitor {
    public private(set) var isOnline: Bool = true

    @ObservationIgnored private let monitor = NWPathMonitor()
    @ObservationIgnored private let queue = DispatchQueue(label: "uxkit.network.monitor")
    @ObservationIgnored private var started = false

    public init() {}

    /// Idempotent: a second call does nothing. The monitor cancels on deinit.
    public func start() {
        guard !started else { return }
        started = true
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            // The handler runs on `queue`; the observable state is main-actor only.
            Task { @MainActor [weak self] in
                self?.isOnline = online
            }
        }
        monitor.start(queue: queue)
    }

    // VERIFY: Swift 5 mode allows reading main-actor state in deinit. Swift 6 will
    // want `nonisolated(unsafe)` on the monitor.
    deinit {
        monitor.cancel()
    }
}

/// Compact offline bar. It reserves no space while online, so it can sit at the
/// top of a screen without moving the content below it.
public struct NetworkBanner: View {
    private let provided: NetworkMonitor?
    @State private var owned: NetworkMonitor?

    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Uses a monitor the app already started, so every offline surface agrees.
    public init(monitor: NetworkMonitor) {
        self.provided = monitor
    }

    /// Owns and starts a private monitor.
    public init() {
        self.provided = nil
    }

    private var monitor: NetworkMonitor? { provided ?? owned }

    public var body: some View {
        Group {
            if let monitor, !monitor.isOnline {
                bar.transition(bannerTransition)
            }
        }
        .animation(Motion.out(Motion.Duration.standard, reduceMotion: reduceMotion),
                   value: monitor?.isOnline ?? true)
        .task { @MainActor in
            guard provided == nil, owned == nil else { return }
            let fresh = NetworkMonitor()
            owned = fresh
            fresh.start()
        }
    }

    /// Reduce motion drops the slide and keeps the fade.
    private var bannerTransition: AnyTransition {
        reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity)
    }

    private var bar: some View {
        HStack(spacing: 8) {
            Image(systemName: "wifi.slash")
                .font(theme.body(size: 13).weight(.semibold))
            Text("No connection")
                .font(theme.body(size: 13).weight(.semibold))
            Spacer(minLength: 0)
        }
        .foregroundStyle(theme.warning)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(theme.rule))
        .padding(.horizontal, 16)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("No internet connection")
    }
}
