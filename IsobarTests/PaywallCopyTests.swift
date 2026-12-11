import XCTest
import StoreKitTest
@testable import Isobar

@MainActor
final class PaywallCopyTests: XCTestCase {
    func testTrialLineWhenEligible() {
        XCTAssertEqual(PaywallCopy.trialLine(displayPrice: "$19.99", period: .year, freeTrialDays: 7, eligible: true),
                       "7 days free, then $19.99/year")
        XCTAssertEqual(PaywallCopy.trialLine(displayPrice: "$2.99", period: .month, freeTrialDays: 1, eligible: true),
                       "1 day free, then $2.99/month")
    }

    func testNoTrialLineWhenIneligibleOrNoFreeTrial() {
        XCTAssertNil(PaywallCopy.trialLine(displayPrice: "$19.99", period: .year, freeTrialDays: 7, eligible: false))
        XCTAssertNil(PaywallCopy.trialLine(displayPrice: "$19.99", period: .year, freeTrialDays: nil, eligible: true))
    }

    /// Fails closed: until the App Store has confirmed eligibility, no trial and no trial button.
    func testTrialLineAndButtonForUnknownIneligibleAndEligible() {
        let cases: [(eligible: Bool?, line: String?, button: String)] = [
            (nil, nil, "Subscribe"),
            (false, nil, "Subscribe"),
            (true, "7 days free, then $19.99/year", "Start free trial"),
        ]
        for c in cases {
            let line = PaywallCopy.trialLine(displayPrice: "$19.99", period: .year, freeTrialDays: 7, eligible: c.eligible)
            XCTAssertEqual(line, c.line, "eligible: \(String(describing: c.eligible))")
            XCTAssertEqual(PaywallCopy.purchaseTitle(showsTrial: line != nil), c.button,
                           "eligible: \(String(describing: c.eligible))")
        }
    }

    func testPriceLineAndPeriodNames() {
        XCTAssertEqual(PaywallCopy.priceLine(displayPrice: "$2.99", period: .month), "$2.99/month")
        XCTAssertEqual(PaywallCopy.priceLine(displayPrice: "€21,99", period: .year), "€21,99/year")
        XCTAssertEqual(BillingPeriod.year.title, "Yearly")
        XCTAssertEqual(BillingPeriod.month.title, "Monthly")
    }

    func testFreeTrialDaysFromOfferPeriod() {
        XCTAssertEqual(PaywallCopy.freeDays(unit: .week, value: 1), 7)
        XCTAssertEqual(PaywallCopy.freeDays(unit: .day, value: 3), 3)
        XCTAssertNil(PaywallCopy.freeDays(unit: .month, value: 1))
    }

    func testPurchaseButtonTitle() {
        XCTAssertEqual(PaywallCopy.purchaseTitle(showsTrial: true), "Start free trial")
        XCTAssertEqual(PaywallCopy.purchaseTitle(showsTrial: false), "Subscribe")
    }

    /// The real lines, built from the StoreKit configuration's products, never from literals.
    func testPlansFromTheStoreKitConfiguration() async throws {
        executionTimeAllowance = 60
        let session = try await StoreKitTestSupport.attachedSession()
        defer { withExtendedLifetime(session) {} }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = Store(snapshots: SnapshotStore(directory: dir))
        try await StoreKitTestSupport.withTimeout(.seconds(10), "Store.load()") { await store.load() }

        let plans = store.products.compactMap { PaywallPlan(product: $0, eligibleForTrial: true) }
        XCTAssertEqual(plans.map(\.period), [.year, .month], "yearly first")
        guard plans.count == 2 else { return }
        XCTAssertEqual(plans[0].trialLine, "7 days free, then $19.99/year")
        XCTAssertEqual(plans[0].priceLine, "$19.99/year")
        XCTAssertEqual(plans[1].trialLine, "7 days free, then $2.99/month")
        XCTAssertEqual(plans[1].priceLine, "$2.99/month")

        let ineligible = store.products.compactMap { PaywallPlan(product: $0, eligibleForTrial: false) }
        XCTAssertEqual(ineligible.map(\.trialLine), [nil, nil])
        let unknown = store.products.compactMap { PaywallPlan(product: $0, eligibleForTrial: nil) }
        XCTAssertEqual(unknown.map(\.trialLine), [nil, nil], "unknown eligibility shows no trial")
        XCTAssertEqual(unknown.map(\.priceLine), ["$19.99/year", "$2.99/month"])
    }
}
