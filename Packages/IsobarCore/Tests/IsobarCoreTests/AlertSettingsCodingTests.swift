import XCTest
@testable import IsobarCore

final class AlertSettingsCodingTests: XCTestCase {
    func testDecodesOldShapeKeepingValues() throws {
        let json = #"{"leadHours":6,"quietStartHour":23}"#.data(using: .utf8)!
        let s = try JSONDecoder().decode(AlertSettings.self, from: json)
        var expected = AlertSettings()
        expected.leadHours = 6
        expected.quietStartHour = 23
        XCTAssertEqual(s, expected)
    }

    func testCallBudgetDecodesOldShapeKeepingValues() throws {
        let json = #"{"count":9}"#.data(using: .utf8)!
        let b = try JSONDecoder().decode(CallBudget.self, from: json)
        XCTAssertEqual(b, CallBudget(day: "", count: 9))
    }
}
