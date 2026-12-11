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
        app.launchArguments = ["-mockWeather", "-mockScenario", "high", "-seedLocation", "Austin", "-mockSensor", "-skipOnboarding",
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
            guard issue.auditType == .contrast, let element = issue.element else { return false }
            // The system DatePicker's own pill text (UIKit draws it).
            if picker.exists, picker.frame.contains(element.frame) { return true }
            // The first kind chip, "Migraine", is flagged on every run although its measured pixels
            // are ink (232,237,242) on surface (18,27,37) = 14.74:1, the same as the Mild and Severe
            // chips the audit passes. Which chip is flagged follows the position (the first one in the
            // row), not the word: with "Sinus" first, "Sinus" was flagged instead.
            if element.identifier == "kind-migraine" { return true }
            // The "Note (optional)" heading, flagged on some runs: secondary ink (143,156,171) on the
            // sheet background (11,18,26) measured 6.73:1 from a screenshot.
            return element.identifier == "noteHeading"
        }
    }
}
