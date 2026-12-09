import Foundation
import Observation
import RevenueCat

public enum BillingError: Error, Equatable, LocalizedError {
    case notConfigured
    case packageNotFound(String)
    case generic
    case cancelled
    /// Ask to Buy or SCA: the purchase is waiting for approval, so it is neither
    /// a failure nor a grant. Listen to `customerInfoStream` for the outcome.
    case pending
    case nothingToRestore
    case noOffering
    /// The RevenueCat identity does not match the signed-in account yet, so a
    /// purchase would attach to the anonymous id and never reach the backend.
    case identityNotReady

    public var errorDescription: String? {
        switch self {
        case .notConfigured: "Purchases are unavailable right now."
        case .packageNotFound: "That plan is no longer available."
        case .generic: "Purchase failed. Please try again."
        case .cancelled: "Purchase cancelled."
        case .pending: "Waiting for approval. You will be notified when it completes."
        case .nothingToRestore: "No previous purchase was found."
        case .noOffering: "Plans are unavailable right now."
        case .identityNotReady: "Still signing you in. Try again in a moment."
        }
    }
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
    /// False until the first `CustomerInfo` arrives. A paywall gate should wait
    /// for this instead of treating the initial `false` as "not subscribed".
    public private(set) var hasLoadedEntitlement = false
    public private(set) var packages: [BillingPackage] = []
    /// False when the key was missing or refused; every call then throws `.notConfigured`.
    public let isConfigured: Bool

    @ObservationIgnored private var rcPackages: [String: Package] = [:]
    @ObservationIgnored private var warnedAboutEntitlement = false
    /// The RevenueCat user id the app expects. Set by `identify`, checked before
    /// every purchase.
    @ObservationIgnored private var expectedUserId: String?
    @ObservationIgnored private var tail: Task<Void, Never>?
    @ObservationIgnored private var streamTask: Task<Void, Never>?

    public init(apiKey: String) {
        let apiKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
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

    /// Pass nil on sign-out. Returns false when the identity could not be applied,
    /// so a caller can refuse a purchase that would otherwise attach to the
    /// anonymous RevenueCat id. `isPremium` keeps its last verified value.
    @discardableResult
    public func identify(userId: String?) async -> Bool {
        guard isConfigured else { return false }
        do {
            try await enqueue { [self] in
                // Inside the queue: a purchase already waiting must not observe a
                // new expectation against the old RevenueCat identity.
                expectedUserId = userId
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
            return true
        } catch {
            return false
        }
    }

    /// Loads the current offering into `packages`, with trial eligibility per package.
    /// Throws `.noOffering` when the project has no current offering, which would
    /// otherwise render an empty paywall with nothing to explain it.
    public func loadOfferings() async throws {
        guard isConfigured else { throw BillingError.notConfigured }
        do {
          try await enqueue { [self] in
            guard let current = try await Purchases.shared.offerings().current,
                  !current.availablePackages.isEmpty else {
                rcPackages = [:]
                packages = []
                throw BillingError.noOffering
            }
            let available = current.availablePackages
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
        } catch let error as BillingError {
          throw error
        } catch is CancellationError {
          throw BillingError.cancelled
        } catch {
          throw BillingError.generic
        }
    }

    public func purchase(packageId: String) async throws {
        guard isConfigured else { throw BillingError.notConfigured }
        do {
            try await enqueue { [self] in
                // Never buy or restore on the anonymous id. The store would charge,
                // the app would show premium from local CustomerInfo, and the
                // webhook would ignore a non-UUID id, so the backend never learns.
                try await requireIdentity()
                guard let pkg = rcPackages[packageId] else { throw BillingError.packageNotFound(packageId) }
                let result = try await Purchases.shared.purchase(package: pkg)
                if result.userCancelled { throw BillingError.cancelled }
                apply(result.customerInfo)
            }
        } catch let error as BillingError {
            throw error
        } catch {
            throw Self.mapPurchaseError(error)
        }
    }

    /// Throws `.nothingToRestore` when restore succeeds but grants no `premium`.
    public func restore() async throws {
        guard isConfigured else { throw BillingError.notConfigured }
        do {
          try await enqueue { [self] in
            // The same identity rule as purchase: a restore on the anonymous id
            // would grant premium locally and never reach the backend.
            try await requireIdentity()
            apply(try await Purchases.shared.restorePurchases())
            if !isPremium { throw BillingError.nothingToRestore }
          }
        } catch let error as BillingError {
          throw error
        } catch is CancellationError {
          throw BillingError.cancelled
        } catch {
          throw BillingError.generic
        }
    }

    // MARK: Helpers

    /// Makes RevenueCat act as the signed-in account. A failed `identify` must not
    /// block a sale forever, so this retries the login once and only then gives up.
    private func requireIdentity() async throws {
        guard let expectedUserId else { throw BillingError.identityNotReady }
        if Purchases.shared.appUserID != expectedUserId {
            let (info, _) = try await Purchases.shared.logIn(expectedUserId)
            apply(info)
        }
        guard Purchases.shared.appUserID == expectedUserId else { throw BillingError.identityNotReady }
    }

    private func apply(_ info: CustomerInfo) {
        isPremium = info.entitlements[Self.entitlementId]?.isActive == true
        hasLoadedEntitlement = true
        #if DEBUG
        if !warnedAboutEntitlement, info.entitlements[Self.entitlementId] == nil, !info.entitlements.all.isEmpty {
            warnedAboutEntitlement = true
            // The usual cause of "premium never unlocks": the project's entitlement
            // has a different identifier, so every gate reads false forever.
            print("[BillingKit] No '\(Self.entitlementId)' entitlement. RevenueCat returned: "
                  + info.entitlements.all.keys.sorted().joined(separator: ", "))
        }
        #endif
    }

    /// Ask to Buy and SCA arrive as thrown errors, not as `userCancelled`.
    /// Mapping them keeps the UI from offering "try again" on a pending purchase.
    /// Unmapped SDK errors never reach the UI, so raw SDK text cannot leak.
    nonisolated static func mapPurchaseError(_ error: Error) -> Error {
        if error is CancellationError { return BillingError.cancelled }
        guard let code = error as? ErrorCode else { return BillingError.generic }
        switch code {
        case .purchaseCancelledError: return BillingError.cancelled
        case .paymentPendingError: return BillingError.pending
        default: return BillingError.generic
        }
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
