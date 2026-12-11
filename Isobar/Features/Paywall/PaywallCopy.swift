import Foundation
import StoreKit

enum BillingPeriod: Equatable, Sendable {
    case month, year

    var title: String {
        switch self {
        case .month: String(localized: "Monthly")
        case .year: String(localized: "Yearly")
        }
    }

    fileprivate var suffix: String {
        switch self {
        case .month: String(localized: "month")
        case .year: String(localized: "year")
        }
    }
}

/// Paywall lines built from a product's own price and offer, so the price is never a literal.
enum PaywallCopy {
    /// "$19.99/year".
    static func priceLine(displayPrice: String, period: BillingPeriod) -> String {
        "\(displayPrice)/\(period.suffix)"
    }

    /// "7 days free, then $19.99/year", only for a free-trial offer and a user the App Store has
    /// confirmed is eligible. Unknown eligibility (nil) shows no trial.
    static func trialLine(displayPrice: String, period: BillingPeriod, freeTrialDays: Int?, eligible: Bool?) -> String? {
        guard eligible == true, let days = freeTrialDays, days > 0 else { return nil }
        let price = priceLine(displayPrice: displayPrice, period: period)
        return days == 1
            ? String(localized: "1 day free, then \(price)")
            : String(localized: "\(days) days free, then \(price)")
    }

    /// Length of a free trial in days, for trials counted in days or weeks.
    static func freeDays(unit: Product.SubscriptionPeriod.Unit, value: Int) -> Int? {
        switch unit {
        case .day: value
        case .week: value * 7
        default: nil
        }
    }

    static func purchaseTitle(showsTrial: Bool) -> String {
        showsTrial ? String(localized: "Start free trial") : String(localized: "Subscribe")
    }

    static let headline = String(localized: "Isobar Pro")
    static let bullets: [(symbol: String, title: String, detail: String?)] = [
        ("person.crop.circle", String(localized: "Alerts tuned to your personal pressure threshold"),
         String(localized: "Moderate and high pressure-drop alerts")),
        ("chart.xyaxis.line", String(localized: "48-hour forecast and full history"), nil),
        ("rectangle.on.rectangle", String(localized: "All widgets, including Lock Screen"), nil),
        ("sun.horizon", String(localized: "Morning pressure summary"), nil),
    ]
    static let learning = String(localized: "Learns your personal pressure threshold after about 5 logged headaches")
    static let renewal = String(localized: "Payment is charged to your Apple Account when you confirm. The subscription renews automatically unless you cancel at least 24 hours before the end of the current period. Manage or cancel it in Settings.")
}

/// One subscription option on the paywall.
struct PaywallPlan: Identifiable {
    let product: Product
    let period: BillingPeriod
    let priceLine: String
    let trialLine: String?

    var id: String { product.id }

    /// Nil for a product that is not a monthly or yearly subscription.
    init?(product: Product, eligibleForTrial: Bool?) {
        guard let subscription = product.subscription else { return nil }
        let period: BillingPeriod
        switch (subscription.subscriptionPeriod.unit, subscription.subscriptionPeriod.value) {
        case (.year, 1): period = .year
        case (.month, 1): period = .month
        default: return nil
        }
        let offer = subscription.introductoryOffer
        let days = offer.flatMap { $0.paymentMode == .freeTrial ? PaywallCopy.freeDays(unit: $0.period.unit, value: $0.period.value * $0.periodCount) : nil }
        self.product = product
        self.period = period
        self.priceLine = PaywallCopy.priceLine(displayPrice: product.displayPrice, period: period)
        self.trialLine = PaywallCopy.trialLine(displayPrice: product.displayPrice, period: period,
                                               freeTrialDays: days, eligible: eligibleForTrial)
    }
}
