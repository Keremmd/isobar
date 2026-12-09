import XCTest
@testable import IsobarCore

final class AlertCopyTests: XCTestCase {
    private var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Chicago")!
        return c
    }

    private func date(_ h: Int, _ m: Int = 0) -> Date {
        cal.date(from: DateComponents(year: 2027, month: 1, day: 10, hour: h, minute: m))!
    }

    private func window(_ s: Int, _ e: Int, drop: Double = 6.8) -> RiskWindow {
        RiskWindow(id: "w\(s)", start: date(s), end: date(e), peak: .high, maxDrop12: drop)
    }

    func testAlertCopyUsesUnit() {
        let w = window(12, 17)
        XCTAssertEqual(AlertCopy.body(window: w, unit: .inHg, calendar: cal), "Pressure is dropping 0.20 inHg by 5 PM. Plan ahead.")
        XCTAssertTrue(AlertCopy.body(window: w, unit: .hPa, calendar: cal).contains("6.8 hPa"))
    }

    func testAlertCopyNamesTheBottomOfTheDrop() {
        var w = window(12, 21)
        w.lowest = date(16)
        XCTAssertEqual(AlertCopy.body(window: w, unit: .inHg, calendar: cal), "Pressure is dropping 0.20 inHg by 4 PM. Plan ahead.")
    }

    func testTitles() {
        XCTAssertEqual(AlertCopy.title(.high), "Big pressure drop ahead")
        XCTAssertEqual(AlertCopy.title(.moderate), "Pressure drop ahead")
    }

    func testSummaryCopy() {
        XCTAssertEqual(AlertCopy.summary(windows: [], unit: .inHg, calendar: cal), "Today looks steady. No big pressure drops expected.")
        XCTAssertEqual(AlertCopy.summary(windows: [window(14, 20)], unit: .inHg, calendar: cal), "Pressure drop expected 2–8 PM today.")
        XCTAssertEqual(AlertCopy.summary(windows: [window(10, 14)], unit: .inHg, calendar: cal), "Pressure drop expected 10 AM–2 PM today.")
    }
}
