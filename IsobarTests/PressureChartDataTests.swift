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
                      windows: [RiskWindow] = [], headaches: [Date] = []) -> PressureChartData {
        PressureChartData(series: series, windows: windows, headaches: headaches, now: now ?? t0,
                          isPro: isPro, unit: .hPa, calendar: calendar)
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

    func testFreeWindowsAreClippedToTheFreeRange() {
        let windows = [RiskWindow(id: "a", start: at(20), end: at(30), peak: .high, maxDrop12: 7),
                       RiskWindow(id: "b", start: at(30), end: at(36), peak: .moderate, maxDrop12: 3)]
        let d = data(points(Array(-24...48)), windows: windows)
        XCTAssertEqual(d.windows.count, 1)
        XCTAssertEqual(d.windows.first?.start, at(20))
        XCTAssertEqual(d.windows.first?.end, at(24))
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
