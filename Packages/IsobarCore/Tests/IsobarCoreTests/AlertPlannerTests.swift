import XCTest
@testable import IsobarCore

final class AlertPlannerTests: XCTestCase {
    private func calendar(_ tz: String = "America/Chicago") -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: tz)!
        return c
    }

    private func date(_ d: Int, _ h: Int, _ m: Int = 0, month: Int = 1, year: Int = 2027, tz: String = "America/Chicago") -> Date {
        calendar(tz).date(from: DateComponents(year: year, month: month, day: d, hour: h, minute: m))!
    }

    private func window(_ id: String, start: Date, end: Date, peak: RiskLevel = .high) -> RiskWindow {
        RiskWindow(id: id, start: start, end: end, peak: peak, maxDrop12: 6.8)
    }

    private func plan(_ windows: [RiskWindow], settings: AlertSettings = AlertSettings(), now: Date? = nil,
                      delivered: [String: Date] = [:], tz: String = "America/Chicago") -> [PlannedAlert] {
        AlertPlanner.plan(windows: windows, settings: settings, unit: .inHg, now: now ?? date(10, 6),
                          delivered: delivered, calendar: calendar(tz))
    }

    private func isoWindow(start: Date, end: Date) -> RiskWindow {
        window(RiskWindows.windowID(for: start), start: start, end: end)
    }

    private func deliveredAt(_ start: Date) -> [String: Date] {
        ["isobar.window." + RiskWindows.windowID(for: start): start.addingTimeInterval(-3 * 3600)]
    }

    func testDeliveredWindowCoversShiftedWindow() {
        let out = plan([isoWindow(start: date(10, 14), end: date(10, 18))], now: date(10, 11),
                       delivered: deliveredAt(date(10, 13)))
        XCTAssertTrue(out.isEmpty)
    }

    func testDeliveredWindowInsideLongerCandidateCovers() {
        let out = plan([isoWindow(start: date(10, 10), end: date(10, 16))], now: date(10, 9),
                       delivered: deliveredAt(date(10, 13)))
        XCTAssertTrue(out.isEmpty)
    }

    func testDistantWindowNotCovered() {
        let out = plan([isoWindow(start: date(10, 20), end: date(10, 23))], now: date(10, 11),
                       delivered: deliveredAt(date(10, 13)))
        XCTAssertEqual(out.map(\.id), ["isobar.window." + RiskWindows.windowID(for: date(10, 20))])
    }

    func testFiresLeadHoursBefore() {
        let out = plan([window("a", start: date(10, 15), end: date(10, 20))])
        XCTAssertEqual(out.map(\.fireDate), [date(10, 12)])
        XCTAssertEqual(out.first?.id, "isobar.window.a")
        XCTAssertEqual(out.first?.title, "Big pressure drop ahead")
    }

    func testPastFireTimeFiresSoon() {
        let now = date(10, 13)
        let out = plan([window("a", start: date(10, 15), end: date(10, 20))], now: now)
        XCTAssertEqual(out.map(\.fireDate), [now.addingTimeInterval(60)])
    }

    func testQuietHoursShiftToMorning() {
        let shifted = plan([window("a", start: date(11, 2), end: date(11, 9))], now: date(10, 12))
        XCTAssertEqual(shifted.map(\.fireDate), [date(11, 7)])
        let skipped = plan([window("b", start: date(11, 1), end: date(11, 6))], now: date(10, 12))
        XCTAssertTrue(skipped.isEmpty)
    }

    func testNonCrossingQuietRange() {
        var s = AlertSettings()
        s.quietStartHour = 1
        s.quietEndHour = 5
        let out = plan([window("a", start: date(10, 8), end: date(10, 20)), window("b", start: date(10, 9), end: date(10, 20))],
                       settings: s, now: date(10, 0))
        // a fires 05:00 (outside [1,5)), b fires 06:00
        XCTAssertEqual(out.map(\.fireDate), [date(10, 5), date(10, 6)])
        let shifted = plan([window("c", start: date(10, 5), end: date(10, 20))], settings: s, now: date(10, 0))
        // fire 02:00 is quiet -> 05:00
        XCTAssertEqual(shifted.map(\.fireDate), [date(10, 5)])
    }

    func testFreeTierOnlyHigh() {
        let out = plan([window("m", start: date(10, 15), end: date(10, 20), peak: .moderate)])
        XCTAssertTrue(out.isEmpty)
        var s = AlertSettings()
        s.minimum = .moderate
        XCTAssertEqual(plan([window("m", start: date(10, 15), end: date(10, 20), peak: .moderate)], settings: s).count, 1)
    }

    func testMaxTwoPerDay() {
        let ws = [window("c", start: date(10, 18), end: date(10, 21)),
                  window("a", start: date(10, 12), end: date(10, 15)),
                  window("b", start: date(10, 14), end: date(10, 17))]
        let out = plan(ws, now: date(10, 6))
        XCTAssertEqual(out.map(\.id), ["isobar.window.a", "isobar.window.b"])
    }

    func testAlreadyNotifiedSkipped() {
        XCTAssertTrue(plan([window("a", start: date(10, 15), end: date(10, 20))], delivered: ["isobar.window.a": date(10, 7)]).isEmpty)
    }

    func testDeliveredAlertsCountTowardDailyCap() {
        let delivered = ["isobar.window.x": date(10, 7), "isobar.window.y": date(10, 8)]
        let ws = [window("a", start: date(10, 15), end: date(10, 20)),
                  window("b", start: date(11, 15), end: date(11, 20))]
        let out = plan(ws, now: date(10, 9), delivered: delivered)
        XCTAssertEqual(out.map(\.id), ["isobar.window.b"])
    }

    func testSummaryIdsInDeliveredDoNotCountTowardCap() {
        let delivered = ["isobar.summary.2027-01-10": date(10, 7), "isobar.window.x": date(10, 8)]
        let out = plan([window("a", start: date(10, 15), end: date(10, 20))], now: date(10, 9), delivered: delivered)
        XCTAssertEqual(out.map(\.id), ["isobar.window.a"])
    }

    func testDisabledReturnsEmpty() {
        var s = AlertSettings()
        s.enabled = false
        XCTAssertTrue(plan([window("a", start: date(10, 15), end: date(10, 20))], settings: s).isEmpty)
    }

    func testBeyond48hIgnored() {
        XCTAssertTrue(plan([window("a", start: date(10, 6).addingTimeInterval(49 * 3600), end: date(13, 20))]).isEmpty)
        XCTAssertEqual(plan([window("a", start: date(10, 6).addingTimeInterval(48 * 3600), end: date(13, 20))]).count, 1)
    }

    func testQuietHoursAcrossDSTSpringForward() {
        let tz = "America/New_York"
        let now = date(13, 12, month: 3, tz: tz)
        let w = window("dst", start: date(14, 3, 30, month: 3, tz: tz), end: date(14, 10, month: 3, tz: tz))
        let out = plan([w], now: now, tz: tz)
        XCTAssertEqual(out.map(\.fireDate), [date(14, 7, month: 3, tz: tz)])
        XCTAssertEqual(out.first?.fireDate.timeIntervalSince1970, 1_805_022_000) // 2027-03-14 11:00 UTC == 07:00 EDT
    }

    func testMorningSummary() {
        var s = AlertSettings()
        XCTAssertNil(AlertPlanner.morningSummary(windows: [], settings: s, unit: .inHg, now: date(10, 6), calendar: calendar()))
        s.morningSummaryHour = 7
        let w = window("a", start: date(11, 14), end: date(11, 20))
        let sum = AlertPlanner.morningSummary(windows: [w], settings: s, unit: .inHg, now: date(10, 12), calendar: calendar())
        XCTAssertEqual(sum?.fireDate, date(11, 7))
        XCTAssertEqual(sum?.id, "isobar.summary.2027-01-11")
        XCTAssertEqual(sum?.title, "Today's pressure")
        XCTAssertEqual(sum?.body, "Pressure drop expected 2–8 PM today.")
        let steady = AlertPlanner.morningSummary(windows: [w], settings: s, unit: .inHg, now: date(10, 6), calendar: calendar())
        XCTAssertEqual(steady?.id, "isobar.summary.2027-01-10")
        XCTAssertEqual(steady?.body, "Today looks steady. No big pressure drops expected.")
    }
}
