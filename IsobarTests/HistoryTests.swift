import XCTest
import IsobarCore
@testable import Isobar

final class HistoryTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_799_996_400)

    private func point(_ hours: Double, _ hPa: Double, segment: Int = 0) -> PressurePoint {
        PressurePoint(date: t0.addingTimeInterval(hours * 3600), hPa: hPa, segment: segment)
    }

    // MARK: 24 h pressure change

    func testMaxDropIsTheLargestFallInTheDayBeforeTheEntryHour() throws {
        // 1020 at -24 h, falling 0.5 hPa per hour to the entry.
        let series = (-24...0).map { point(Double($0), 1020 - 0.5 * Double($0 + 24)) }
        let drop = try XCTUnwrap(PressureChange.maxDrop(before: t0.addingTimeInterval(1800), in: series))
        XCTAssertEqual(drop, 12, accuracy: 0.0001)
    }

    func testMaxDropIgnoresSamplesOutsideTheWindow() throws {
        var series = [point(-40, 1040)]                      // a high peak 40 h before: out of range
        series += (-24...0).map { point(Double($0), 1010) }
        series.append(point(3, 1000))                        // after the entry hour: out of range
        let drop = try XCTUnwrap(PressureChange.maxDrop(before: t0, in: series))
        XCTAssertEqual(drop, 0, accuracy: 0.0001)
    }

    func testMaxDropDoesNotCrossLocationSegments() throws {
        let series = (-6...(-1)).map { point(Double($0), 1030, segment: 0) }
            + (0...0).map { point(Double($0), 1010, segment: 1) }
        let drop = try XCTUnwrap(PressureChange.maxDrop(before: t0, in: series))
        XCTAssertEqual(drop, 0, accuracy: 0.0001)
    }

    func testMaxDropIsNilWithoutSamples() {
        XCTAssertNil(PressureChange.maxDrop(before: t0, in: []))
        XCTAssertNil(PressureChange.maxDrop(before: t0, in: [point(-50, 1010)]))
    }

    func testChangeText() {
        XCTAssertEqual(HistoryCopy.change(drop: nil, unit: .inHg), "—")
        XCTAssertEqual(HistoryCopy.change(drop: 0, unit: .inHg), "No drop")
        XCTAssertEqual(HistoryCopy.change(drop: 7.1, unit: .inHg), "Fell 0.21 inHg")
        XCTAssertEqual(HistoryCopy.change(drop: 7.1, unit: .hPa), "Fell 7.1 hPa")
    }

    /// A drop too small to show in the unit reads "No drop", never "Fell 0.00 inHg".
    func testChangeTooSmallForTheUnitIsNoDrop() {
        XCTAssertEqual(HistoryCopy.change(drop: 0.1, unit: .inHg), "No drop")
        XCTAssertEqual(HistoryCopy.change(drop: 0.1, unit: .hPa), "Fell 0.1 hPa")
        XCTAssertEqual(HistoryCopy.change(drop: 0.5, unit: .mmHg), "No drop")
        XCTAssertEqual(HistoryCopy.change(drop: 0.2, unit: .inHg), "Fell 0.01 inHg")
    }

    // MARK: Free history limit

    func testFreeUsersSeeFourteenDays() {
        let now = Date()
        XCTAssertEqual(HistoryLimit.cutoff(now: now, isPro: false), now.addingTimeInterval(-14 * 86_400))
        XCTAssertNil(HistoryLimit.cutoff(now: now, isPro: true))
    }

    // MARK: Insights copy

    func testInsightFound() {
        let result = ThresholdResult(status: .found, threshold: 4.4, sensitivity: 0.72, falseAlarmRate: 0.2, j: 0.52, matchedLogs: 9)
        XCTAssertEqual(HistoryCopy.insight(result, unit: .inHg),
                       "72% of your headaches started after a drop of 0.13 inHg or more within 12 hours.")
        XCTAssertEqual(HistoryCopy.insight(result, unit: .hPa),
                       "72% of your headaches started after a drop of 4.4 hPa or more within 12 hours.")
    }

    func testInsightNoRelationship() {
        let result = ThresholdResult(status: .noRelationship, threshold: nil, sensitivity: 0.3, falseAlarmRate: 0.3, j: 0, matchedLogs: 8)
        XCTAssertEqual(HistoryCopy.insight(result, unit: .inHg),
                       "We haven't found a clear link between pressure and your headaches yet.")
    }

    func testInsightInsufficientDataPluralizes() {
        func text(_ logs: Int) -> String {
            HistoryCopy.insight(ThresholdResult(status: .insufficientData(logs: logs, days: 20), threshold: nil,
                                                sensitivity: 0, falseAlarmRate: 0, j: 0, matchedLogs: logs), unit: .inHg)
        }
        XCTAssertEqual(text(4), "Log 1 more headache to find your personal threshold.")
        XCTAssertEqual(text(2), "Log 3 more headaches to find your personal threshold.")
        XCTAssertEqual(text(0), "Log 5 more headaches to find your personal threshold.")
        XCTAssertEqual(text(5), "Still learning from your logs. Keep logging headaches.")
    }

    func testThresholdRowNotePluralizes() {
        XCTAssertEqual(TodayCopy.thresholdLearning(logged: 4),
                       "Log 1 more headache and Isobar learns the drop that matters to you")
        XCTAssertEqual(TodayCopy.thresholdLearning(logged: 1),
                       "Log 4 more headaches and Isobar learns the drop that matters to you")
        XCTAssertEqual(TodayCopy.thresholdLearning(logged: 5),
                       "Still learning from your logs. Keep logging headaches.")
    }
}
