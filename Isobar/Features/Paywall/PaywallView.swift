import SwiftUI
import StoreKit
import os

/// Isobar Pro: what it adds, yearly (selected) or monthly from the App Store's own prices,
/// the renewal terms, and Restore, Terms and Privacy. The close button works at once.
struct PaywallView: View {
    /// Where it was opened from ("chart", "threshold", "history", "insights", "settings",
    /// "widget", "onboarding"); logged on the device only.
    let source: String

    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var selectedID: String?
    @State private var isPurchasing = false
    @State private var isRestoring = false
    @State private var message: String?
    @State private var legal: LegalDocument?
    @State private var isClosing = false

    private static let log = Logger(subsystem: "com.isobar.app", category: "paywall")

    init(source: String) {
        self.source = source
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                closeRow
                header
                    .padding(.top, 4)
                benefits
                    .padding(.top, 28)
                plansSection
                    .padding(.top, 30)
                if let message {
                    Text(message)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.color(for: .high))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 14)
                        .accessibilityIdentifier("paywallMessage")
                }
                Text(PaywallCopy.renewal)
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 18)
                    .accessibilityIdentifier("paywallRenewal")
                links
                    .padding(.top, 10)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 16)
        }
        .scrollIndicators(.hidden)
        .accessibilityIdentifier("paywallScroll")
        .background(Theme.background.ignoresSafeArea())
        .safeAreaInset(edge: .bottom) { purchaseButton }
        .sheet(item: $legal) { LegalDocumentView(document: $0, showsDone: true) }
        .onChange(of: store.isPro) { _, isPro in if isPro { close() } }
        .onAppear { Self.log.info("Paywall shown from \(source, privacy: .public)") }
        // The launch-time load may have failed (offline, or the App Store not ready yet).
        .task {
            // Every time the paywall appears: load, or re-check the trial (it may have been used).
            if store.products.isEmpty { await store.load() } else { await store.refreshTrialEligibility() }
        }
        .presentationDragIndicator(.visible)
    }

    // MARK: Sections

    private var closeRow: some View {
        HStack {
            Spacer()
            Button { close() } label: {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.secondaryInk)
                    .frame(width: 44, height: 44)
                    .background(Theme.surface, in: .circle)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(String(localized: "Close"))
            .accessibilityIdentifier("paywallClose")
        }
        .padding(.top, 12)
        .padding(.trailing, -6)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: "gauge.with.dots.needle.33percent")
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(Theme.accent)
                .accessibilityHidden(true)
            Text(PaywallCopy.headline)
                .font(.largeTitle.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("paywallTitle")
        }
    }

    private var benefits: some View {
        VStack(alignment: .leading, spacing: 18) {
            ForEach(Array(PaywallCopy.bullets.enumerated()), id: \.offset) { index, bullet in
                HStack(alignment: .firstTextBaseline, spacing: 14) {
                    Image(systemName: bullet.symbol)
                        .font(.body)
                        .foregroundStyle(Theme.accent)
                        .frame(width: 26)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(bullet.title)
                            .font(.body.weight(.medium))
                            .foregroundStyle(Theme.ink)
                        if let detail = bullet.detail {
                            Text(detail)
                                .font(.subheadline)
                                .foregroundStyle(Theme.secondaryInk)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("benefit-\(index + 1)")
            }
            Text(PaywallCopy.learning)
                .font(.footnote)
                .foregroundStyle(Theme.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 40)
                .accessibilityIdentifier("paywallLearning")
        }
    }

    // MARK: Plans

    private var plans: [PaywallPlan] {
        store.products.compactMap { PaywallPlan(product: $0, eligibleForTrial: store.isEligibleForTrial) }
            .sorted { $0.period == .year && $1.period != .year }
    }

    private var selected: PaywallPlan? {
        let plans = self.plans
        return plans.first { $0.id == selectedID } ?? plans.first { $0.period == .year } ?? plans.first
    }

    @ViewBuilder
    private var plansSection: some View {
        let plans = self.plans
        if !plans.isEmpty {
            VStack(spacing: 12) {
                ForEach(plans) { plan in planRow(plan) }
            }
        } else if store.loadFailed {
            VStack(alignment: .leading, spacing: 12) {
                Text("Couldn't load the prices. Check your connection and try again.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Button(String(localized: "Try again")) { Task { await store.load() } }
                    .buttonStyle(QuietButtonStyle())
            }
        } else {
            ProgressView()
                .frame(maxWidth: .infinity, minHeight: 120)
        }
    }

    private func planRow(_ plan: PaywallPlan) -> some View {
        let isSelected = plan.id == selected?.id
        return Button { selectedID = plan.id } label: {
            HStack(spacing: 14) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? Theme.accent : Theme.secondaryInk)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(plan.period.title)
                        .font(.headline)
                        .foregroundStyle(Theme.ink)
                    Text(plan.trialLine ?? plan.priceLine)
                        .font(.subheadline)
                        .foregroundStyle(isSelected ? Theme.ink : Theme.secondaryInk)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
            .background(Theme.surface, in: .rect(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18)
                .strokeBorder(isSelected ? Theme.accent : Theme.hairline, lineWidth: isSelected ? 2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier(plan.period == .year ? "plan-yearly" : "plan-monthly")
    }

    // MARK: Actions

    private var links: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 4) { linkButtons }
            VStack(alignment: .leading, spacing: 0) { linkButtons }
        }
    }

    @ViewBuilder
    private var linkButtons: some View {
        linkButton(String(localized: "Restore purchases"), id: "restore") { Task { await restore() } }
            .disabled(isRestoring || isPurchasing)
        linkButton(LegalDocument.terms.title, id: "terms") { legal = .terms }
        linkButton(LegalDocument.privacy.title, id: "privacy") { legal = .privacy }
    }

    private func linkButton(_ title: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.accent)
                .padding(.horizontal, 8)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    private var purchaseButton: some View {
        Button { Task { await purchase() } } label: {
            if isPurchasing {
                ProgressView().tint(Theme.onAccent)
            } else {
                Text(PaywallCopy.purchaseTitle(showsTrial: selected?.trialLine != nil))
            }
        }
        .buttonStyle(PrimaryButtonStyle())
        .disabled(selected == nil || isPurchasing || isRestoring)
        .accessibilityIdentifier("purchase")
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .padding(.bottom, 6)
        // Solid, not a fade: text scrolling under the button is hidden, never shown half-faded
        // at a contrast nobody can read.
        .background {
            Theme.background
                .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
                .ignoresSafeArea()
        }
    }

    /// Dismisses once, whichever of the close button, a purchase or the Pro change gets there first.
    private func close() {
        guard !isClosing else { return }
        isClosing = true
        dismiss()
    }

    private func purchase() async {
        guard let plan = selected else { return }
        message = nil
        isPurchasing = true
        defer { isPurchasing = false }
        do {
            switch try await store.purchase(plan.product) {
            case .purchased: close()
            case .pending: message = String(localized: "Your purchase is waiting for approval. Pro unlocks as soon as it's approved.")
            case .cancelled: break
            }
        } catch {
            Self.log.error("Purchase failed: \(error.localizedDescription, privacy: .public)")
            message = String(localized: "Couldn't complete the purchase: \(error.localizedDescription)")
        }
    }

    private func restore() async {
        message = nil
        isRestoring = true
        defer { isRestoring = false }
        do {
            try await store.restore()
        } catch StoreKitError.userCancelled {
            return
        } catch {
            message = String(localized: "Couldn't restore purchases: \(error.localizedDescription)")
            return
        }
        if store.isPro {
            close()
        } else {
            message = String(localized: "No Isobar Pro subscription was found for this Apple Account.")
        }
    }
}
