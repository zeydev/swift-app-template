import BillingKit
import DesignKit
import SwiftUI

/// The screen the template never had: a real paywall on top of `BillingService`.
///
/// It renders `PaywallPlan`, which owns the ordering and the trial copy rules, so
/// this view never decides that a plan is cheaper or that a trial exists.
struct PaywallScreen: View {
    let billing: BillingService
    let privacyURL: URL?
    let termsURL: URL?
    let onClose: () -> Void

    @Environment(\.theme) private var theme
    @Environment(\.openURL) private var openURL

    @State private var plan: PaywallPlan?
    @State private var selectedId: String?
    @State private var loading = false
    @State private var attempted = false
    @State private var working = false
    @State private var message: String?

    private var selectedRow: PaywallPlan.Row? {
        plan?.rows.first { $0.id == selectedId }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if billing.isPremium {
                premiumState
            } else {
                plans
            }
            footer
        }
        .background(theme.background.ignoresSafeArea())
        .interactiveDismissDisabled(working)
        .task { await load() }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Go premium")
                    .font(theme.display(size: 30))
                    .foregroundStyle(theme.text)
                Text("One purchase, every device.")
                    .font(theme.body(size: 14))
                    .foregroundStyle(theme.textMuted)
            }
            Spacer()
            Button {
                onClose()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(theme.textMuted)
                    .frame(width: 36, height: 36)
                    .background(theme.surface, in: Circle())
            }
            .accessibilityLabel("Close")
            .disabled(working)
        }
        .padding(.horizontal, 24)
        .padding(.top, 20)
        .padding(.bottom, 12)
    }

    // MARK: Plans

    @ViewBuilder private var plans: some View {
        // The first body pass runs before `.task`. Treat "not attempted yet" as
        // loading so the unavailable state cannot flash for one frame.
        if plan == nil && (loading || !attempted) {
            Spacer()
            ProgressView("Loading plans")
                .tint(theme.accent)
            Spacer()
        } else if let plan, !plan.isEmpty {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(plan.rows) { row in
                        planRow(row)
                    }
                    if let message {
                        Text(message)
                            .font(theme.body(size: 13))
                            .foregroundStyle(theme.danger)
                            .padding(.top, 4)
                    }
                    Text("Prices come from the App Store and are charged through your Apple ID. Cancel any time in Settings.")
                        .font(theme.body(size: 12))
                        .foregroundStyle(theme.textMuted)
                        .padding(.top, 4)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 16)
            }
        } else {
            Spacer()
            VStack(spacing: 10) {
                Image(systemName: "bag")
                    .font(.system(size: 28))
                    .foregroundStyle(theme.textMuted)
                Text("Plans are unavailable right now.")
                    .font(theme.body(size: 15))
                    .foregroundStyle(theme.textMuted)
                if let message {
                    Text(message)
                        .font(theme.body(size: 13))
                        .foregroundStyle(theme.danger)
                        .multilineTextAlignment(.center)
                }
                Button("Try again") { Task { await load() } }
                    .buttonStyle(SecondaryButtonStyle())
                    .disabled(loading)
            }
            .padding(24)
            Spacer()
        }
    }

    private func planRow(_ row: PaywallPlan.Row) -> some View {
        let selected = row.id == selectedId
        return Button {
            selectedId = row.id
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(selected ? theme.accent : theme.rule)
                    .padding(.top, 1)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(row.title)
                            .font(theme.body(size: 16).weight(.semibold))
                            .foregroundStyle(theme.text)
                        if let badge = row.badge {
                            Text(badge)
                                .font(theme.body(size: 10).weight(.bold))
                                .textCase(.uppercase)
                                .foregroundStyle(theme.background)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(theme.accent, in: Capsule())
                        }
                        Spacer(minLength: 8)
                        VStack(alignment: .trailing, spacing: 1) {
                            Text(row.price)
                                .font(theme.body(size: 16).weight(.semibold))
                                .foregroundStyle(theme.text)
                                .monospacedDigit()
                            if !row.periodLabel.isEmpty {
                                Text(row.periodLabel)
                                    .font(theme.body(size: 11))
                                    .foregroundStyle(theme.textMuted)
                            }
                        }
                    }

                    if let trial = row.trialText {
                        Text(trial)
                            .font(theme.body(size: 12).weight(.semibold))
                            .foregroundStyle(theme.positive)
                    } else if let note = row.eligibilityNote {
                        Text(note)
                            .font(theme.body(size: 12))
                            .foregroundStyle(theme.textMuted)
                    }

                    if let percent = row.savingsPercent, let basis = row.savingsBasis {
                        Text(savingsCopy(percent: percent, basis: basis))
                            .font(theme.body(size: 12))
                            .foregroundStyle(theme.textMuted)
                    }
                }
            }
            .padding(14)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 16))
            .overlay {
                RoundedRectangle(cornerRadius: 16)
                    .stroke(selected ? theme.accent : theme.rule, lineWidth: selected ? 2 : 1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityLabel("\(row.title), \(row.price) \(row.periodLabel)")
    }

    // MARK: Premium

    private var premiumState: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 44))
                .foregroundStyle(theme.positive)
            Text("You're premium")
                .font(theme.display(size: 24))
                .foregroundStyle(theme.text)
            Text("Everything in the app is unlocked on this Apple ID.")
                .font(theme.body(size: 14))
                .foregroundStyle(theme.textMuted)
                .multilineTextAlignment(.center)
            Button("Manage subscription") {
                if let url = URL(string: "https://apps.apple.com/account/subscriptions") {
                    openURL(url)
                }
            }
            .buttonStyle(SecondaryButtonStyle())
            Spacer()
        }
        .padding(24)
    }

    // MARK: Footer

    @ViewBuilder private var footer: some View {
        if !billing.isPremium {
            VStack(spacing: 10) {
                if let selectedRow {
                    Button(purchaseTitle(for: selectedRow)) {
                        Task { await purchase(selectedRow) }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(working || loading)
                }

                HStack(spacing: 16) {
                    Button("Restore") { Task { await restore() } }
                        .disabled(working)
                    if let termsURL {
                        Button("Terms") { openURL(termsURL) }
                    }
                    if let privacyURL {
                        Button("Privacy") { openURL(privacyURL) }
                    }
                }
                .font(theme.body(size: 12).weight(.semibold))
                .foregroundStyle(theme.textMuted)
                .frame(minHeight: 36)
            }
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .padding(.bottom, 18)
            .background(theme.background)
        }
    }

    private func purchaseTitle(for row: PaywallPlan.Row) -> String {
        row.trialText == nil ? "Continue" : "Start free trial"
    }

    private func savingsCopy(percent: Int, basis: PaywallPlan.SavingsBasis) -> String {
        switch basis {
        case .comparedToMonthly: return "Save \(percent)% compared with monthly."
        case .comparedToAnnual: return "Save \(percent)% compared with one year."
        }
    }

    // MARK: Actions

    private func load() async {
        attempted = true
        guard billing.isConfigured else {
            message = "Subscriptions are not configured yet. Add the RevenueCat key."
            return
        }
        guard !loading else { return }
        loading = true
        defer { loading = false }

        do {
            if billing.packages.isEmpty {
                try await billing.loadOfferings()
            }
            let next = PaywallPlan(packages: billing.packages)
            plan = next
            if selectedId == nil || next.rows.first(where: { $0.id == selectedId }) == nil {
                selectedId = next.recommendedRow?.id ?? next.rows.first?.id
            }
            message = nil
        } catch {
            message = error.localizedDescription
        }
    }

    private func purchase(_ row: PaywallPlan.Row) async {
        guard !working else { return }
        working = true
        message = nil
        defer { working = false }

        do {
            try await billing.purchase(packageId: row.packageId)
            onClose()
        } catch BillingError.cancelled {
            // The user backed out of the App Store sheet. Nothing to say.
        } catch BillingError.pending {
            message = BillingError.pending.localizedDescription
        } catch {
            message = error.localizedDescription
        }
    }

    private func restore() async {
        guard !working else { return }
        working = true
        message = nil
        defer { working = false }

        do {
            try await billing.restore()
            onClose()
        } catch BillingError.nothingToRestore {
            message = BillingError.nothingToRestore.localizedDescription
        } catch BillingError.cancelled {
        } catch {
            message = error.localizedDescription
        }
    }
}
