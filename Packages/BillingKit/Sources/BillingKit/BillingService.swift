import Foundation
import Observation
import RevenueCat

public enum BillingError: Error, Equatable {
    case notConfigured
    case packageNotFound(String)
    case cancelled
    case nothingToRestore
}

/// One paywall row, built from the current RevenueCat offering.
public struct BillingPackage: Identifiable, Equatable, Sendable {
    public let id: String            // RevenueCat package identifier, e.g. "$rc_annual"
    public let productId: String
    public let localizedPrice: String
    public let trial: TrialEligibility
}

/// RevenueCat wrapper. The `premium` entitlement is the only source of
/// `isPremium`; never derive it from a stored preference.
@MainActor @Observable
public final class BillingService {
    public static let entitlementId = "premium"

    public private(set) var isPremium = false
    public private(set) var packages: [BillingPackage] = []
    /// False when the key was missing or refused; every call then throws `.notConfigured`.
    public let isConfigured: Bool

    @ObservationIgnored private var rcPackages: [String: Package] = [:]
    @ObservationIgnored private var tail: Task<Void, Never>?
    @ObservationIgnored private var streamTask: Task<Void, Never>?

    public init(apiKey: String) {
        guard !apiKey.isEmpty,
              !BillingRules.isBlockedTestKey(apiKey, isDebugBuild: BillingRules.isDebugBuild) else {
            isConfigured = false
            return
        }
        Purchases.logLevel = BillingRules.isDebugBuild ? .debug : .warn
        // Anonymous until identify(userId:). RevenueCat app user id = Supabase user id.
        Purchases.configure(withAPIKey: apiKey)
        isConfigured = true
        streamTask = Task { [weak self] in
            for await info in Purchases.shared.customerInfoStream {
                self?.apply(info)
            }
        }
    }

    // MARK: Serialized calls
    // Identity, offerings, purchase and restore share one queue so a sign-out cannot race a purchase.

    private func enqueue<T: Sendable>(_ op: @escaping @MainActor () async throws -> T) async throws -> T {
        let previous = tail
        let task = Task { @MainActor () throws -> T in
            await previous?.value
            return try await op()
        }
        tail = Task { _ = try? await task.value }
        return try await task.value
    }

    /// Pass nil on sign-out. Never throws; on failure `isPremium` keeps its last verified value.
    public func identify(userId: String?) async {
        guard isConfigured else { return }
        _ = try? await enqueue { [self] in
            if let userId {
                if Purchases.shared.appUserID != userId {
                    let (info, _) = try await Purchases.shared.logIn(userId)
                    apply(info)
                } else {
                    apply(try await Purchases.shared.customerInfo())
                }
            } else if !Purchases.shared.isAnonymous {
                apply(try await Purchases.shared.logOut())
            } else {
                isPremium = false
            }
        }
    }

    /// Loads the current offering into `packages`, with trial eligibility per package.
    public func loadOfferings() async throws {
        guard isConfigured else { throw BillingError.notConfigured }
        try await enqueue { [self] in
            let available = try await Purchases.shared.offerings().current?.availablePackages ?? []
            // VERIFY: async overload `checkTrialOrIntroDiscountEligibility(packages:)` returns [Package: IntroEligibility].
            let eligibility = await Purchases.shared.checkTrialOrIntroDiscountEligibility(packages: available)
            rcPackages = Dictionary(available.map { ($0.identifier, $0) }, uniquingKeysWith: { first, _ in first })
            packages = available.map { pkg in
                BillingPackage(
                    id: pkg.identifier,
                    productId: pkg.storeProduct.productIdentifier,
                    localizedPrice: pkg.localizedPriceString,
                    trial: Self.map(eligibility[pkg]?.status,
                                    hasIntro: pkg.storeProduct.introductoryDiscount != nil)
                )
            }
        }
    }

    public func purchase(packageId: String) async throws {
        guard isConfigured else { throw BillingError.notConfigured }
        try await enqueue { [self] in
            guard let pkg = rcPackages[packageId] else { throw BillingError.packageNotFound(packageId) }
            let result = try await Purchases.shared.purchase(package: pkg)
            if result.userCancelled { throw BillingError.cancelled }
            apply(result.customerInfo)
        }
    }

    /// Throws `.nothingToRestore` when restore succeeds but grants no `premium`.
    public func restore() async throws {
        guard isConfigured else { throw BillingError.notConfigured }
        try await enqueue { [self] in
            apply(try await Purchases.shared.restorePurchases())
            if !isPremium { throw BillingError.nothingToRestore }
        }
    }

    // MARK: Helpers

    private func apply(_ info: CustomerInfo) {
        isPremium = info.entitlements[Self.entitlementId]?.isActive == true
    }

    /// An unanswered or failed check stays `.unknown`, never `.eligible`.
    nonisolated static func map(_ status: IntroEligibilityStatus?, hasIntro: Bool) -> TrialEligibility {
        switch status {
        case .eligible?: return hasIntro ? .eligible : .ineligible
        case .ineligible?, .noIntroOfferExists?: return .ineligible
        case .unknown?, nil: return .unknown
        @unknown default: return .unknown
        }
    }
}
