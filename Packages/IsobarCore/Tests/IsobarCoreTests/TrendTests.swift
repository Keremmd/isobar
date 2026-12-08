import XCTest
@testable import IsobarCore

final class TrendTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000) // top of an hour

    private func series(_ values: [Double], startHour: Int = 0, segment: Int = 0, step: Int = 1) -> [PressurePoint] {
        values.enumerated().map { i, v in
            PressurePoint(date: t0.addingTimeInterval(Double(startHour + i * step) * 3600), hPa: v, segment: segment)
        }
    }

    func testInterpolatesBetweenHours() {
        let s = series([1010, 1012])
        XCTAssertEqual(PressureInterpolation.hPa(at: t0.addingTimeInterval(1800), in: s)!, 1011, accuracy: 1e-9)
        XCTAssertEqual(PressureInterpolation.hPa(at: t0, in: s), 1010)
        XCTAssertEqual(PressureInterpolation.hPa(at: t0.addingTimeInterval(3600), in: s), 1012)
    }

    func testNoValueOutsideSeriesOrAcrossGapsAndSegments() {
        let s = series([1010, 1012])
        XCTAssertNil(PressureInterpolation.hPa(at: t0.addingTimeInterval(-60), in: s))
        XCTAssertNil(PressureInterpolation.hPa(at: t0.addingTimeInterval(3660), in: s))
        let gap = series([1010]) + series([1012], startHour: 3)
        XCTAssertNil(PressureInterpolation.hPa(at: t0.addingTimeInterval(3600), in: gap), "a 3 h gap is not bridged")
        let twoHour = series([1010]) + series([1012], startHour: 2)
        XCTAssertEqual(PressureInterpolation.hPa(at: t0.addingTimeInterval(3600), in: twoHour)!, 1011, accuracy: 1e-9)
        let jump = series([1010]) + series([1012], startHour: 1, segment: 1)
        XCTAssertNil(PressureInterpolation.hPa(at: t0.addingTimeInterval(1800), in: jump))
    }

    func testTrendThresholds() {
        XCTAssertEqual(PressureTrend.classify(change: 0.5), .rising)
        XCTAssertEqual(PressureTrend.classify(change: 0.49), .steady)
        XCTAssertEqual(PressureTrend.classify(change: -0.49), .steady)
        XCTAssertEqual(PressureTrend.classify(change: -0.5), .falling)
    }

    func testTrendUsesThreeHoursUpToNow() {
        // 1016, 1015.8, 1015.4, 1015.0, 1014.0: at hour 3 the 3 h change is −1.0.
        let s = series([1016, 1015.8, 1015.4, 1015.0, 1014.0])
        XCTAssertEqual(PressureTrend.compute(series: s, now: t0.addingTimeInterval(3 * 3600)), .falling)
        XCTAssertEqual(PressureTrend.compute(series: series([1016, 1016.1, 1016.2, 1016.3]), now: t0.addingTimeInterval(3 * 3600)), .steady)
        XCTAssertEqual(PressureTrend.compute(series: series([1010, 1011, 1012, 1013]), now: t0.addingTimeInterval(3 * 3600)), .rising)
    }

    func testTrendIsNilWithoutThreeHoursOfData() {
        XCTAssertNil(PressureTrend.compute(series: series([1016, 1015]), now: t0.addingTimeInterval(3600)))
        let jump = series([1016, 1016]) + series([1012, 1012], startHour: 2, segment: 1)
        XCTAssertNil(PressureTrend.compute(series: jump, now: t0.addingTimeInterval(3 * 3600)), "no trend across a location change")
    }

    func testTrendTitles() {
        XCTAssertEqual(PressureTrend.rising.title, "rising")
        XCTAssertEqual(PressureTrend.steady.title, "steady")
        XCTAssertEqual(PressureTrend.falling.title, "falling")
    }
}
