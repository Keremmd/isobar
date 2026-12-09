import XCTest
import IsobarCore
@testable import Isobar

final class TodayCopyTests: XCTestCase {
    private var calendar: Calendar!
    /// Tuesday 2027-01-05 10:00 America/Chicago.
    private var t0: Date!

    override func setUp() {
        calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        calendar.locale = Locale(identifier: "en_US")
        t0 = calendar.date(from: DateComponents(year: 2027, month: 1, day: 5, hour: 10))!
    }

    private func at(_ hours: Double) -> Date { t0.addingTimeInterval(hours * 3600) }

    func testDetailRunsFromWindowStartToTheBottomOfTheDrop() {
        let window = RiskWindow(id: "w", start: at(4), end: at(14), peak: .moderate, maxDrop12: 7.1, lowest: at(10))
        let headline = Headline(level: .moderate, start: at(4), drop12: 7.1)
        XCTAssertEqual(TodayCopy.detail(headline: headline, windows: [window], unit: .inHg, calendar: calendar),
                       "Drop of 0.21 inHg expected · Tue 2 PM–8 PM")
    }

    func testDetailFallsBackToWindowEndWithoutLowest() {
        let window = RiskWindow(id: "w", start: at(4), end: at(10), peak: .moderate, maxDrop12: 7.1)
        let headline = Headline(level: .moderate, start: at(4), drop12: 7.1)
        XCTAssertEqual(TodayCopy.detail(headline: headline, windows: [window], unit: .inHg, calendar: calendar),
                       "Drop of 0.21 inHg expected · Tue 2 PM–8 PM")
        let flat = RiskWindow(id: "w", start: at(4), end: at(10), peak: .moderate, maxDrop12: 7.1, lowest: at(4))
        XCTAssertEqual(TodayCopy.detail(headline: headline, windows: [flat], unit: .inHg, calendar: calendar),
                       "Drop of 0.21 inHg expected · Tue 2 PM–8 PM", "a bottom at the start says nothing; use the end")
    }

    func testDetailUsesTheWindowHoldingTheHeadlineStart() {
        let early = RiskWindow(id: "a", start: at(1), end: at(3), peak: .moderate, maxDrop12: 3.2)
        let late = RiskWindow(id: "b", start: at(6), end: at(18), peak: .high, maxDrop12: 7, lowest: at(14))
        let headline = Headline(level: .high, start: at(8), drop12: 6.4)
        XCTAssertEqual(TodayCopy.detail(headline: headline, windows: [early, late], unit: .hPa, calendar: calendar),
                       "Drop of 6.4 hPa expected · Tue 4 PM–Wed 12 AM")
    }

    func testDetailForLowHeadline() {
        let headline = Headline(level: .low, start: nil, drop12: 0.4)
        XCTAssertEqual(TodayCopy.detail(headline: headline, windows: [], unit: .inHg, calendar: calendar),
                       "Steady for the next 12 hours")
    }

    func testBadgeLabel() {
        XCTAssertEqual(RiskBadge.label(level: .moderate, start: at(4), calendar: calendar), "Moderate risk from 2 PM")
        XCTAssertEqual(RiskBadge.label(level: .high, start: at(-1), calendar: calendar), "High risk from 9 AM")
        XCTAssertEqual(RiskBadge.label(level: .low, start: nil, calendar: calendar), "Low risk")
    }

    func testChartSummaryFalling() {
        // 30.05 inHg ≈ 1017.6 hPa, 29.84 inHg ≈ 1010.5 hPa, lowest at Tuesday 8 PM.
        let series = (0...24).map { h -> PressurePoint in
            let hPa = h <= 10 ? 1017.6 - 0.71 * Double(h) : 1010.5 + 0.1 * Double(h - 10)
            return PressurePoint(date: at(Double(h)), hPa: hPa, segment: 0)
        }
        XCTAssertEqual(TodayCopy.chartSummary(series: series, now: t0, end: at(24), unit: .inHg, calendar: calendar),
                       "Pressure falls from 30.05 to 29.84 inches by Tuesday 8 PM")
    }

    func testChartSummaryRisingAndSteady() {
        let rising = (0...24).map { PressurePoint(date: at(Double($0)), hPa: 1010 + 0.25 * Double($0), segment: 0) }
        XCTAssertEqual(TodayCopy.chartSummary(series: rising, now: t0, end: at(24), unit: .hPa, calendar: calendar),
                       "Pressure rises from 1010.0 to 1016.0 hectopascals by Wednesday 10 AM")
        let flat = (0...24).map { PressurePoint(date: at(Double($0)), hPa: 1016 + 0.01 * Double($0 % 2), segment: 0) }
        XCTAssertEqual(TodayCopy.chartSummary(series: flat, now: t0, end: at(24), unit: .inHg, calendar: calendar),
                       "Pressure holds near 30.00 inches through Wednesday 10 AM")
    }

    func testChartSummaryWithoutData() {
        XCTAssertEqual(TodayCopy.chartSummary(series: [], now: t0, end: at(24), unit: .inHg, calendar: calendar),
                       "No pressure forecast yet")
    }

    func testUpdatedAgoOnlyAfterTwoHours() {
        XCTAssertNil(TodayCopy.updatedAgo(fetchedAt: t0, now: at(2)))
        XCTAssertEqual(TodayCopy.updatedAgo(fetchedAt: t0, now: at(2.1)), "Updated 2 h ago")
        XCTAssertEqual(TodayCopy.updatedAgo(fetchedAt: t0, now: at(30)), "Updated 30 h ago")
    }
}
