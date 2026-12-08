import Foundation

/// A render-ready paywall built from the packages `BillingService` already loaded.
///
/// The plan is pure data. It does not import RevenueCat, does not call the store,
/// and does not own entitlement truth: `BillingService.isPremium` stays the only
/// answer to "is this user paid". It only turns `[BillingPackage]` plus trial
/// eligibility into ordered rows a view can draw.
///
/// Nothing here invents a value. A price is always the package's own localized
/// string, and `savingsPercent` is nil unless two of those strings parse to
/// comparable numbers in the same currency.
public struct PaywallPlan: Sendable {

    // MARK: Row

    public struct Row: Identifiable, Equatable, Sendable {
        /// The RevenueCat package identifier. Also the row's identity.
        public let id: String
        /// Pass this to `BillingService.purchase(packageId:)`.
        public let packageId: String
        /// A default label: "Annual", "Monthly", "Lifetime" or "Plan". Replace it
        /// when the offering carries better display names.
        public let title: String
        /// The package's own localized price string, copied unchanged.
        public let price: String
        /// "per year", "per month", "one time", or empty when the period is unknown.
        public let periodLabel: String
        /// "Recommended" on the recommended row, otherwise nil.
        public let badge: String?
        /// Free trial copy. Non-nil only for `.eligible`, so `.ineligible` and
        /// `.unknown` never read as a free trial.
        public let trialText: String?
        /// Neutral copy for `.unknown`, where the SDK could not answer. It makes no
        /// claim about a trial, a price or a charge.
        public let eligibilityNote: String?
        public let isRecommended: Bool
        /// Whole percent cheaper than `savingsBasis`. Nil when the plan cannot prove it.
        public let savingsPercent: Int?
        /// What `savingsPercent` is measured against, so a view can label it.
        public let savingsBasis: SavingsBasis?
        public let period: Period
    }

    public enum Period: String, Equatable, Sendable {
        case annual, monthly, lifetime, other
    }

    public enum SavingsBasis: String, Equatable, Sendable {
        case comparedToMonthly, comparedToAnnual
    }

    // MARK: Copy

    /// The only free trial sentence this package can justify. Widths and durations
    /// are not known here, because RevenueCat reports eligibility without the offer.
    static let freeTrialCopy = "Includes a free trial"
    static let neutralEligibilityCopy = "Trial availability is confirmed at checkout."
    static let recommendedBadgeCopy = "Recommended"

    // MARK: State

    /// Annual, then monthly, then lifetime, then anything unrecognized. The order is
    /// stable within a rank, so the offering's own order survives.
    public let rows: [Row]

    public var isEmpty: Bool { rows.isEmpty }

    public var recommendedRow: Row? {
        rows.first { $0.isRecommended }
    }

    // MARK: Init

    /// - Parameters:
    ///   - packages: The packages `BillingService.loadOfferings()` produced.
    ///   - eligibility: Optional fresher eligibility keyed by package id, for
    ///     example after a restore. A missing key falls back to `package.trial`,
    ///     which the service already filled in.
    public init(packages: [BillingPackage], eligibility: [String: TrialEligibility] = [:]) {
        let ordered = Self.ordered(packages)

        var entries: [(package: BillingPackage, period: Period, state: TrialEligibility, amount: Decimal?)] = []
        entries.reserveCapacity(ordered.count)
        for package in ordered {
            entries.append((
                package: package,
                period: Self.period(for: package),
                state: eligibility[package.id] ?? package.trial,
                amount: Self.decimal(from: package.localizedPrice)
            ))
        }

        // The first monthly row is the savings baseline for the annual row.
        var monthly: (amount: Decimal, price: String)?
        for entry in entries where entry.period == .monthly {
            guard let amount = entry.amount else { continue }
            monthly = (amount, entry.package.localizedPrice)
            break
        }

        // A lifetime price has no recurring equivalent, so the only honest
        // comparison is against a single year of the annual plan.
        let annual = entries.first { $0.period == .annual && $0.amount != nil }

        let recommendedId = Self.recommendedId(in: entries)

        self.rows = entries.map { entry in
            let isRecommended = entry.package.id == recommendedId

            var savingsPercent: Int?
            var savingsBasis: SavingsBasis?
            if let amount = entry.amount {
                switch entry.period {
                case .annual:
                    if let monthly,
                       Self.sameCurrency(entry.package.localizedPrice, monthly.price),
                       let saving = Self.percentSaving(baseline: monthly.amount, amount: amount / 12) {
                        savingsPercent = saving
                        savingsBasis = .comparedToMonthly
                    }
                case .lifetime:
                    if let annual,
                       let annualAmount = annual.amount,
                       Self.sameCurrency(entry.package.localizedPrice, annual.package.localizedPrice),
                       let saving = Self.percentSaving(baseline: annualAmount, amount: amount) {
                        savingsPercent = saving
                        savingsBasis = .comparedToAnnual
                    }
                case .monthly, .other:
                    break
                }
            }

            return Row(
                id: entry.package.id,
                packageId: entry.package.id,
                title: Self.title(for: entry.period),
                price: entry.package.localizedPrice,
                periodLabel: Self.periodLabel(for: entry.period),
                badge: isRecommended ? Self.recommendedBadgeCopy : nil,
                trialText: entry.state == .eligible ? Self.freeTrialCopy : nil,
                eligibilityNote: entry.state == .unknown ? Self.neutralEligibilityCopy : nil,
                isRecommended: isRecommended,
                savingsPercent: savingsPercent,
                savingsBasis: savingsBasis,
                period: entry.period
            )
        }
    }
}

// MARK: - Pure helpers

extension PaywallPlan {

    private static func ordered(_ packages: [BillingPackage]) -> [BillingPackage] {
        packages.enumerated()
            .sorted { lhs, rhs in
                let left = rank(lhs.element)
                let right = rank(rhs.element)
                if left != right { return left < right }
                return lhs.offset < rhs.offset
            }
            .map(\.element)
    }

    private static func rank(_ package: BillingPackage) -> Int {
        switch period(for: package) {
        case .annual: return 0
        case .monthly: return 1
        case .lifetime: return 2
        case .other: return 3
        }
    }

    /// The service exposes package and product identifiers, not a period, so the
    /// period comes from the identifiers RevenueCat and the store already use.
    private static func period(for package: BillingPackage) -> Period {
        let haystack = (package.id + " " + package.productId).lowercased()
        if haystack.contains("life") || haystack.contains("forever") { return .lifetime }
        if haystack.contains("annual") || haystack.contains("year") { return .annual }
        if haystack.contains("month") { return .monthly }
        return .other
    }

    /// A confirmed trial on the annual plan is the strongest reason to recommend it.
    /// Otherwise the cheapest per month wins. Lifetime is excluded from that
    /// comparison because it has no month to compare.
    private static func recommendedId(
        in entries: [(package: BillingPackage, period: Period, state: TrialEligibility, amount: Decimal?)]
    ) -> String? {
        if let trial = entries.first(where: { $0.period == .annual && $0.state == .eligible }) {
            return trial.package.id
        }

        var cheapest: (id: String, perMonth: Decimal)?
        for entry in entries {
            guard let amount = entry.amount else { continue }
            let perMonth: Decimal
            switch entry.period {
            case .annual: perMonth = amount / 12
            case .monthly: perMonth = amount
            case .lifetime, .other: continue
            }
            if let current = cheapest, current.perMonth <= perMonth { continue }
            cheapest = (entry.package.id, perMonth)
        }
        if let cheapest { return cheapest.id }

        // A single row needs no comparison to be the only sensible choice.
        return entries.count == 1 ? entries[0].package.id : nil
    }

    private static func title(for period: Period) -> String {
        switch period {
        case .annual: return "Annual"
        case .monthly: return "Monthly"
        case .lifetime: return "Lifetime"
        case .other: return "Plan"
        }
    }

    private static func periodLabel(for period: Period) -> String {
        switch period {
        case .annual: return "per year"
        case .monthly: return "per month"
        case .lifetime: return "one time"
        case .other: return ""
        }
    }

    /// `(baseline - amount) / baseline`, whole percent, nil unless it is a real
    /// saving. Used only when both numbers came from localized price strings.
    private static func percentSaving(baseline: Decimal, amount: Decimal) -> Int? {
        guard baseline > 0, amount > 0, amount < baseline else { return nil }
        let ratio = (1 - amount / baseline) * 100
        let percent = Int(NSDecimalNumber(decimal: ratio).doubleValue.rounded())
        return percent > 0 ? percent : nil
    }

    private static func sameCurrency(_ lhs: String, _ rhs: String) -> Bool {
        guard !lhs.isEmpty, !rhs.isEmpty else { return false }
        return currencySignature(lhs) == currencySignature(rhs)
    }

    /// Everything that is not a digit, a separator or whitespace, which is the
    /// currency marker in every locale RevenueCat formats for.
    private static func currencySignature(_ localizedPrice: String) -> String {
        localizedPrice.filter { character in
            !(character.isASCII && character.isNumber)
                && character != "."
                && character != ","
                && !character.isWhitespace
        }
        .lowercased()
    }

    /// Parses a localized price such as "$4.99", "4,99 €" or "US$1,299.00".
    /// Returns nil rather than guessing, so no price and no saving is invented.
    static func decimal(from localizedPrice: String) -> Decimal? {
        let separators: Set<Character> = [".", ","]

        var digits = ""
        for character in localizedPrice
        where (character.isASCII && character.isNumber) || separators.contains(character) {
            digits.append(character)
        }
        guard digits.contains(where: { $0.isASCII && $0.isNumber }) else { return nil }

        // One or two digits after the last separator means it is the decimal mark.
        // Three or more means grouping, so the value is a whole number.
        let lastSeparator = digits.lastIndex(where: { separators.contains($0) })
        var hasDecimalMark = false
        if let lastSeparator {
            let tail = digits[digits.index(after: lastSeparator)...]
            hasDecimalMark = tail.count == 1 || tail.count == 2
        }

        // Keep the digits. The decimal mark becomes ".", every other separator is a
        // grouping mark and is dropped.
        var normalized = ""
        for index in digits.indices {
            let character = digits[index]
            if separators.contains(character) {
                if let lastSeparator, index == lastSeparator, hasDecimalMark {
                    normalized.append(".")
                }
            } else {
                normalized.append(character)
            }
        }

        guard !normalized.isEmpty,
              let value = Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX")),
              value > 0 else { return nil }
        return value
    }
}
