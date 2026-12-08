import XCTest
@testable import IsobarCore

final class CallBudgetTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Istanbul")!
        return c
    }()

    private let noon = Date(timeIntervalSince1970: 1_800_000_000)

    func testTwelveCallsThenBlocked() {
        var budget = CallBudget()
        for _ in 0..<CallBudget.dailyLimit {
            XCTAssertTrue(budget.canCall(now: noon, calendar: calendar))
            budget.record(now: noon, calendar: calendar)
        }
        XCTAssertEqual(budget.count, 12)
        XCTAssertFalse(budget.canCall(now: noon, calendar: calendar))
    }

    func testNewDayResets() {
        var budget = CallBudget()
        for _ in 0..<CallBudget.dailyLimit {
            budget.record(now: noon, calendar: calendar)
        }
        XCTAssertFalse(budget.canCall(now: noon, calendar: calendar))

        let nextDay = noon.addingTimeInterval(24 * 3600)
        XCTAssertTrue(budget.canCall(now: nextDay, calendar: calendar))
        budget.record(now: nextDay, calendar: calendar)
        XCTAssertEqual(budget.count, 1)
    }

    func testStaleRule() {
        XCTAssertFalse(CallBudget.isStale(lastFetch: noon.addingTimeInterval(-59 * 60), now: noon))
        XCTAssertTrue(CallBudget.isStale(lastFetch: noon.addingTimeInterval(-61 * 60), now: noon))
        XCTAssertTrue(CallBudget.isStale(lastFetch: nil, now: noon))
    }
}
