import XCTest

/// Accessibility Inspector's audit on the log sheet and the History screen (seeded with
/// entries, as Pro), at the default size and at AX3.
@MainActor
final class SheetAuditTests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }

    func testLogSheetDefault() throws { try audit(sheet: "log", waitFor: "logSheetTitle", extra: []) }
    func testLogSheetAX3() throws { try audit(sheet: "log", waitFor: "logSheetTitle", extra: Self.ax3) }
    func testHistoryDefault() throws { try audit(sheet: "history", waitFor: "historyTitle", extra: ["-seedHeadaches", "6", "-debugPro"]) }
    func testHistoryAX3() throws { try audit(sheet: "history", waitFor: "historyTitle", extra: ["-seedHeadaches", "6", "-debugPro"] + Self.ax3) }

    private static let ax3 = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]

    private func audit(sheet: String, waitFor: String, extra: [String]) throws {
        let app = XCUIApplication()
        app.launchArguments = ["-mockWeather", "-mockScenario", "high", "-seedLocation", "Austin", "-mockSensor",
                               "-openSheet", sheet, "-disableAnimations"] + extra
        app.launch()
        let marker = app.descendants(matching: .any)[waitFor]
        XCTAssertTrue(marker.waitForExistence(timeout: 20))
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "\(sheet)-\(extra.contains { $0.contains("Accessibility") } ? "ax3" : "default")"
        shot.lifetime = .keepAlways
        add(shot)
        let picker = app.datePickers.firstMatch
        try app.performAccessibilityAudit { issue in
            // Only the system DatePicker's own pill text (UIKit draws it) is excused, and only
            // for contrast: anything else on either screen must pass.
            guard issue.auditType == .contrast, picker.exists, let frame = issue.element?.frame else { return false }
            return picker.frame.contains(frame)
        }
    }
}
