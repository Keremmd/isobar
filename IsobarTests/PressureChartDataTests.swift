import XCTest
import IsobarCore
@testable import Isobar

final class PressureChartDataTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000) // top of an hour
    private var calendar = Calendar(identifier: .gregorian)

    private func at(_ hours: Double) -> Date { t0.addingTimeInterval(hours * 3600) }

    private func points(_ hours: [Int], segment: Int = 0, hPa: Double = 1016) -> [PressurePoint] {
        hours.map { PressurePoint(date: at(Double($0)), hPa: hPa + Double($0) * 0.1, segment: segment) }
    }

    private func data(_ series: [PressurePoint], now: Date? = nil, isPro: Bool = false,
                      threshold: Double? = nil, headaches: [Date] = []) -> PressureChartData {
        PressureChartData(series: series, personalThreshold: threshold, headaches: headaches, now: now ?? t0,
                          isPro: isPro, unit: .hPa, calendar: calendar)
    }

    /// Flat 1016 hPa until hour 2, then −1 hPa an hour for 10 hours, then flat:
    /// Moderate hours lead into High hours.
    private var drop: [PressurePoint] {
        (-24...48).map { h in
            PressurePoint(date: at(Double(h)), hPa: 1016 - Double(min(max(h - 2, 0), 10)), segment: 0)
        }
    }

    private func runs(_ d: PressureChartData) -> [[PressureChartData.Point]] {
        Dictionary(grouping: d.points, by: \.run).sorted { $0.key < $1.key }.map(\.value)
    }

    func testGapsLongerThanTwoHoursBreakTheLine() {
        let d = data(points([-10, -9, -8, -5, -4]), now: at(-4))
        let r = runs(d)
        XCTAssertEqual(r.count, 2)
        XCTAssertEqual(r[0].map(\.date), [at(-10), at(-9), at(-8)])
        XCTAssertEqual(r[1].map(\.date), [at(-5), at(-4)])
    }

    func testTwoHourGapStaysOneLine() {
        let d = data(points([-6, -5, -3]), now: at(-3))
        XCTAssertEqual(runs(d).count, 1)
    }

    func testLocationChangeBreaksTheLine() {
        let d = data(points([-4, -3]) + points([-2, -1], segment: 1), now: at(-1))
        XCTAssertEqual(runs(d).count, 2)
    }

    func testPastAndForecastMeetAtNow() {
        let now = at(0.5)
        let d = data(points(Array(-3...3)), now: now)
        let r = runs(d)
        XCTAssertEqual(r.count, 2)
        XCTAssertEqual(r[0].last?.date, now)
        XCTAssertEqual(r[1].first?.date, now)
        XCTAssertFalse(r[0].contains { $0.isForecast })
        XCTAssertTrue(r[1].allSatisfy { $0.isForecast })
        XCTAssertEqual(d.nowValue!, 1016.05, accuracy: 1e-9)
    }

    func testFreeShows24HoursAheadAndLocksTheRest() {
        let d = data(points(Array(-30...48)))
        XCTAssertEqual(d.points.map(\.date).max(), at(24))
        XCTAssertEqual(d.points.map(\.date).min(), at(-24))
        XCTAssertEqual(d.lockedRange, at(24)...at(48))
        XCTAssertEqual(d.xDomain, at(-24)...at(48))
        XCTAssertFalse(d.isScrollable)
    }

    func testProShows48HoursAheadAndSevenDaysBack() {
        let d = data(points(Array(-168...48)), isPro: true)
        XCTAssertEqual(d.points.map(\.date).max(), at(48))
        XCTAssertEqual(d.points.map(\.date).min(), at(-168))
        XCTAssertNil(d.lockedRange)
        XCTAssertEqual(d.xDomain, at(-168)...at(48))
        XCTAssertTrue(d.isScrollable)
        XCTAssertEqual(d.visibleLength, 72 * 3600)
        XCTAssertEqual(d.initialScroll, at(-24))
    }

    func testBandsShadeEachHourByItsOwnLevel() {
        let series = drop
        let d = data(series, isPro: true)
        let levels = RiskClassifier(personalThreshold: nil).levels(for: series)
        let risky = Dictionary(uniqueKeysWithValues: zip(series.map(\.date), levels).filter { $0.1 >= .moderate })
        XCTAssertTrue(risky.values.contains(.moderate) && risky.values.contains(.high), "fixture has both levels")

        var covered: [Date: RiskLevel] = [:]
        for band in d.bands {
            XCTAssertLessThan(band.start, band.end)
            var hour = band.start
            while hour < band.end {
                covered[hour] = band.level
                hour = hour.addingTimeInterval(3600)
            }
        }
        XCTAssertEqual(covered, risky, "every Moderate or High hour, tinted by its own level")
        for (a, b) in zip(d.bands, d.bands.dropFirst()) {
            XCTAssertTrue(a.end < b.start || a.level != b.level, "touching hours of one level merge")
        }
        XCTAssertEqual(d.bands.first?.level, .moderate, "the drop starts Moderate")
    }

    func testPersonalThresholdChangesTheBands() {
        let general = data(drop, isPro: true)
        let personal = data(drop, isPro: true, threshold: 3)
        XCTAssertNotEqual(general.bands, personal.bands)
    }

    func testFreeBandsStopAtTheFreeRange() throws {
        let shifted = drop.map { PressurePoint(date: $0.date.addingTimeInterval(17 * 3600), hPa: $0.hPa, segment: 0) }
        let d = data(shifted)
        let lastEnd = try XCTUnwrap(d.bands.map(\.end).max(), "the drop starts inside the free 24 hours")
        XCTAssertEqual(lastEnd, at(24), "the band is cut at the end of the free range")
    }

    func testFlatSeriesKeepsACalmScale() {
        let flat = (-24...24).map { PressurePoint(date: at(Double($0)), hPa: 1016, segment: 0) }
        let d = data(flat)
        XCTAssertGreaterThanOrEqual(d.yDomain.upperBound - d.yDomain.lowerBound, 10)
        XCTAssertTrue(d.yDomain.contains(1016))
    }

    func testHeadachesSitOnTheLineInsideTheDomain() {
        let d = data(points(Array(-24...24)), headaches: [at(-2), at(-100)])
        XCTAssertEqual(d.headaches.count, 1)
        XCTAssertEqual(d.headaches.first?.date, at(-2))
        XCTAssertEqual(d.headaches.first!.value, 1016 - 0.2, accuracy: 1e-9)
    }
}
