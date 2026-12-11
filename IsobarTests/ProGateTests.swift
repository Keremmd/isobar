import XCTest
import IsobarCore
@testable import Isobar

final class ProGateTests: XCTestCase {
    private var proSettings: AlertSettings {
        var s = AlertSettings()
        s.enabled = false
        s.leadHours = 6
        s.quietStartHour = 23
        s.quietEndHour = 6
        s.morningSummaryHour = 8
        return s
    }

    func testFreeClampsLeadTimeSummaryAndTier() {
        let clamped = ProGate.clamp(proSettings, isPro: false)
        XCTAssertEqual(clamped.leadHours, 3)
        XCTAssertNil(clamped.morningSummaryHour)
        XCTAssertEqual(clamped.minimum, .high)
        XCTAssertFalse(clamped.enabled, "the free settings are kept")
        XCTAssertEqual(clamped.quietStartHour, 23)
        XCTAssertEqual(clamped.quietEndHour, 6)

        var one = proSettings
        one.leadHours = 1
        XCTAssertEqual(ProGate.clamp(one, isPro: false).leadHours, 3)
    }

    func testProKeepsEverythingAndGetsModerateAlerts() {
        let clamped = ProGate.clamp(proSettings, isPro: true)
        XCTAssertEqual(clamped.leadHours, 6)
        XCTAssertEqual(clamped.morningSummaryHour, 8)
        XCTAssertEqual(clamped.minimum, .moderate)
    }

    func testLockedLeadTimes() {
        XCTAssertEqual(ProGate.leadHourOptions, [1, 3, 6])
        XCTAssertEqual(ProGate.leadHourOptions.filter { ProGate.isLocked(leadHours: $0, isPro: false) }, [1, 6])
        XCTAssertEqual(ProGate.leadHourOptions.filter { ProGate.isLocked(leadHours: $0, isPro: true) }, [])
    }
}

final class SettingsCopyTests: XCTestCase {
    func testHourNames() {
        XCTAssertEqual([0, 7, 11, 12, 13, 22].map(SettingsCopy.hourName), ["12 AM", "7 AM", "11 AM", "12 PM", "1 PM", "10 PM"])
    }

    func testLeadAndVersion() {
        XCTAssertEqual(SettingsCopy.leadName(6), "6 h")
        XCTAssertEqual(SettingsCopy.spokenLeadName(1), "1 hour")
        XCTAssertEqual(SettingsCopy.spokenLeadName(3), "3 hours")
        XCTAssertEqual(SettingsCopy.version(short: "1.0", build: "1"), "Version 1.0 (1)")
    }
}
