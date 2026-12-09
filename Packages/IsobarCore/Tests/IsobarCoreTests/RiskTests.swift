import XCTest
@testable import IsobarCore

final class RiskTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func point(hour: Int, _ hPa: Double) -> PressurePoint {
        PressurePoint(date: t0.addingTimeInterval(Double(hour) * 3600), hPa: hPa, segment: 0)
    }

    func testGeneralThresholds() {
        let c = RiskClassifier(personalThreshold: nil)
        XCTAssertEqual(c.level(drop6: 0, drop12: 6, drop24: 0), .high)
        XCTAssertEqual(c.level(drop6: 0, drop12: 0, drop24: 8), .high)
        XCTAssertEqual(c.level(drop6: 0, drop12: 3, drop24: 0), .moderate)
        XCTAssertEqual(c.level(drop6: 2.5, drop12: 0, drop24: 0), .moderate)
        XCTAssertEqual(c.level(drop6: 2.4, drop12: 2.9, drop24: 7.9), .low)
    }

    func testPersonalThreshold() {
        let c = RiskClassifier(personalThreshold: 4)
        XCTAssertEqual(c.level(drop6: 0, drop12: 4.0, drop24: 0), .high)
        XCTAssertEqual(c.level(drop6: 0, drop12: 2.4, drop24: 0), .moderate)
        XCTAssertEqual(c.level(drop6: 0, drop12: 2.3, drop24: 0), .low)
        XCTAssertEqual(c.level(drop6: 20, drop12: 0, drop24: 20), .low)
    }

    func testTitlesAndOrdering() {
        XCTAssertEqual([RiskLevel.low, .moderate, .high].map(\.title), ["Low", "Moderate", "High"])
        XCTAssertTrue(RiskLevel.low < .high)
    }

    func testLevelsForSeries() {
        let series = (0...12).map { point(hour: $0, 1013 - 0.5 * Double($0)) }
        let levels = RiskClassifier(personalThreshold: nil).levels(for: series)
        XCTAssertEqual(levels.count, series.count)
        XCTAssertEqual(levels[0], .low)
        XCTAssertEqual(levels[12], .high) // drop12 = 6
    }

    func testWindowsMergeSmallGaps() {
        let L = RiskLevel.low, M = RiskLevel.moderate
        let levels = [L, M, M, L, L, M, L, L, L, M]
        let series = (0..<levels.count).map { point(hour: $0, 1013) }
        let windows = RiskWindows.find(series: series, levels: levels)
        XCTAssertEqual(windows.count, 2)
        XCTAssertEqual(windows[0].start, series[1].date)
        XCTAssertEqual(windows[0].end, series[6].date)
        XCTAssertEqual(windows[1].start, series[9].date)
        XCTAssertEqual(windows[1].end, series[9].date.addingTimeInterval(3600))
    }

    func testWindowPeakAndId() {
        let start = ISO8601DateFormatter().date(from: "2027-01-05T14:37:00Z")!
        let series = (0..<4).map {
            PressurePoint(date: start.addingTimeInterval(Double($0) * 3600), hPa: 1013 - Double($0) * 2, segment: 0)
        }
        let levels: [RiskLevel] = [.moderate, .high, .moderate, .low]
        let windows = RiskWindows.find(series: series, levels: levels)
        XCTAssertEqual(windows.count, 1)
        XCTAssertEqual(windows[0].peak, .high)
        XCTAssertEqual(windows[0].id, "2027-01-05T14:00:00Z")
        XCTAssertEqual(windows[0].maxDrop12, 4, accuracy: 1e-9)
    }

    func testWindowLowestIsTheBottomOfTheDrop() {
        let L = RiskLevel.low, M = RiskLevel.moderate
        let hPa = [1016.0, 1014, 1010, 1010, 1011, 1012, 1013]
        let levels = [L, M, M, M, M, L, L]
        let series = hPa.enumerated().map { point(hour: $0.offset, $0.element) }
        let window = try! XCTUnwrap(RiskWindows.find(series: series, levels: levels).first)
        XCTAssertEqual(window.lowest, series[2].date, "earliest of the tied minimum hours")
        XCTAssertEqual(window.end, series[5].date)
    }

    func testWindowDecodesWithoutLowest() throws {
        let json = #"{"id":"w","start":0,"end":3600,"peak":2,"maxDrop12":6.5}"#
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        let old = try decoder.decode(RiskWindow.self, from: Data(json.utf8))
        XCTAssertNil(old.lowest)
        XCTAssertEqual(old.peak, .high)
        XCTAssertEqual(old.maxDrop12, 6.5)

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        let withLowest = RiskWindow(id: "w", start: t0, end: t0.addingTimeInterval(7200), peak: .moderate,
                                    maxDrop12: 3, lowest: t0.addingTimeInterval(3600))
        XCTAssertEqual(try decoder.decode(RiskWindow.self, from: try encoder.encode(withLowest)), withLowest)
    }

    func testHeadlineLooksTwelveHoursAhead() {
        var series = (0..<30).map { point(hour: $0, 1013) }
        series[13].hPa = 1000 // high drop at now+13h: ignored
        series[5].hPa = 1009.5 // 3.5 drop: moderate at now+5h
        for i in 6..<12 { series[i].hPa = 1009.5 }
        let h = HeadlineRisk.compute(series: series, classifier: RiskClassifier(personalThreshold: nil), now: t0)
        XCTAssertEqual(h.level, .moderate)
        XCTAssertEqual(h.start, t0.addingTimeInterval(5 * 3600))
        XCTAssertEqual(h.drop12, 3.5, accuracy: 1e-9)
    }

    func testHeadlineLowWhenNothingAhead() {
        let series = (0..<5).map { point(hour: $0, 1013) }
        let h = HeadlineRisk.compute(series: series, classifier: RiskClassifier(personalThreshold: nil), now: t0.addingTimeInterval(100 * 3600))
        XCTAssertEqual(h, Headline(level: .low, start: nil, drop12: 0))
    }
}
