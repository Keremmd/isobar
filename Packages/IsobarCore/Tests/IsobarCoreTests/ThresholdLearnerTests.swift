import XCTest
@testable import IsobarCore

final class ThresholdLearnerTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000) // exactly on the hour

    private func date(hour: Int) -> Date { t0.addingTimeInterval(Double(hour) * 3600) }

    /// Hourly series (segment 0). Each drop is a 12-hour linear fall ending at `bottom` (hour index),
    /// followed by a 12-hour linear recovery back to baseline (a rise, never a drop).
    private func makeSeries(days: Int, baseline: Double = 1013,
                            drops: [(bottom: Int, size: Double)]) -> [PressurePoint] {
        var values = [Double](repeating: baseline, count: days * 24)
        for d in drops {
            for k in 0...12 {
                let i = d.bottom - 12 + k
                if values.indices.contains(i) { values[i] = baseline - d.size * Double(k) / 12 }
            }
            for j in 1...12 {
                let i = d.bottom + j
                if values.indices.contains(i) { values[i] = baseline - d.size * Double(12 - j) / 12 }
            }
        }
        return values.enumerated().map { PressurePoint(date: date(hour: $0.offset), hPa: $0.element, segment: 0) }
    }

    private let bottoms = [96, 192, 288, 384, 480, 576] // days 4, 8, 12, 16, 20, 24
    private let noiseBottoms = [48, 144, 240, 336, 432, 528, 672] // >= 2 days from any headache

    private func fixture() -> (series: [PressurePoint], headaches: [Date]) {
        let drops = bottoms.map { (bottom: $0, size: 6.0) } + noiseBottoms.map { (bottom: $0, size: 2.0) }
        return (makeSeries(days: 30, drops: drops), bottoms.map { date(hour: $0) })
    }

    func testFindsThresholdFromSyntheticDrops() {
        let (series, headaches) = fixture()
        let r = ThresholdLearner.learn(series: series, headaches: headaches, now: series.last!.date)
        XCTAssertEqual(r.status, .found)
        XCTAssertTrue((2.5...6.0).contains(try XCTUnwrap(r.threshold)))
        XCTAssertEqual(r.sensitivity, 1)
        XCTAssertEqual(r.falseAlarmRate, 0)
        XCTAssertEqual(r.matchedLogs, 6)
    }

    func testInsufficientLogs() {
        let (series, headaches) = fixture()
        let r = ThresholdLearner.learn(series: series, headaches: Array(headaches.prefix(4)), now: series.last!.date)
        XCTAssertEqual(r.status, .insufficientData(logs: 4, days: 30))
        XCTAssertNil(r.threshold)
        XCTAssertEqual(r.j, 0)
    }

    func testInsufficientDays() {
        let series = makeSeries(days: 10, drops: [(bottom: 48, size: 6), (bottom: 96, size: 6), (bottom: 144, size: 6),
                                                  (bottom: 190, size: 6), (bottom: 200, size: 6), (bottom: 220, size: 6)])
        let headaches = [48, 96, 144, 190, 200, 220].map { date(hour: $0) }
        let r = ThresholdLearner.learn(series: series, headaches: headaches, now: series.last!.date)
        XCTAssertEqual(r.status, .insufficientData(logs: 6, days: 10))
    }

    func testNoRelationship() {
        // Headaches at flat hours; the real drops happen elsewhere.
        let drops = (0..<6).map { (bottom: 100 + $0 * 100, size: 6.0) }
        let series = makeSeries(days: 30, drops: drops)
        let headaches = [30, 130 + 12 + 40, 330 + 40, 430 + 40, 530 + 40, 650].map { date(hour: $0) }
        let r = ThresholdLearner.learn(series: series, headaches: headaches, now: series.last!.date)
        XCTAssertEqual(r.matchedLogs, 6)
        XCTAssertEqual(r.status, .noRelationship)
        XCTAssertNil(r.threshold)
    }

    func testIgnoresDataOlderThan90Days() {
        let (series, headaches) = fixture()
        let now = series.last!.date.addingTimeInterval(100 * 86_400)
        let r = ThresholdLearner.learn(series: series, headaches: headaches, now: now)
        XCTAssertEqual(r.status, .insufficientData(logs: 0, days: 0))
    }

    func testTieBreakPicksHighest() {
        let (series, headaches) = fixture()
        let r = ThresholdLearner.learn(series: series, headaches: headaches, now: series.last!.date)
        XCTAssertEqual(r.threshold, 6.0)
        XCTAssertEqual(r.j, 1.0, accuracy: 1e-9)
    }

    func testHeadacheTimeRoundsToNearestHour() {
        let (series, headaches) = fixture()
        let shifted = headaches.map { $0.addingTimeInterval(20 * 60) }
        let r = ThresholdLearner.learn(series: series, headaches: shifted, now: series.last!.date)
        XCTAssertEqual(r.matchedLogs, 6)
        XCTAssertEqual(r.threshold, 6.0)
    }
}
