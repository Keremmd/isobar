import XCTest
import StoreKitTest

/// Accessibility Inspector's audit, run on every scroll position of Today with the mock
/// High scenario, as a free user, at the default text size and at AX3, at two pinned times of
/// day. Each position is attached as a screenshot ("default-morning-1", "ax3-evening-1", …).
///
/// The clock is pinned (`-debugNow`, which also starts from an empty cache and log) and the
/// StoreKit test account has no purchases, so every run lays out the same page: with the real
/// clock the risk line's length, and so the page breaks, changed with the hour.
///
/// Each page is a fresh launch scrolled from the top: an audit scrolls half-shown text into
/// view by itself, and afterwards the scroll view stops answering synthesized drags.
@MainActor
final class AccessibilityAuditTests: XCTestCase {
    private var session: SKTestSession!

    override func setUp() async throws {
        continueAfterFailure = false
        // Purchases made by other UI tests would otherwise make this launch Pro.
        session = try SKTestSession(configurationFileNamed: "Isobar")
        session.resetToDefaultState()
        session.disableDialogs = true
        session.clearTransactions()
    }

    func testAccessibilityAuditDefaultMorning() throws {
        try auditEveryPage(name: "default-morning", at: Self.morning, extra: [])
    }

    func testAccessibilityAuditDefaultEvening() throws {
        try auditEveryPage(name: "default-evening", at: Self.evening, extra: [])
    }

    func testAccessibilityAuditAX3Morning() throws {
        try auditEveryPage(name: "ax3-morning", at: Self.morning, extra: Self.ax3)
    }

    func testAccessibilityAuditAX3Evening() throws {
        try auditEveryPage(name: "ax3-evening", at: Self.evening, extra: Self.ax3)
    }

    private static let ax3 = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
    /// 8:00 and 20:30 on 9 December 2026 on the simulator's clock: the risk window falls later
    /// the same day in the morning and after midnight in the evening, so the risk lines differ.
    private static let morning = pinned(hour: 8, minute: 0)
    private static let evening = pinned(hour: 20, minute: 30)

    private static func pinned(hour: Int, minute: Int) -> String {
        let calendar = Calendar(identifier: .gregorian)
        let date = calendar.date(from: DateComponents(timeZone: .current, year: 2026, month: 12, day: 9,
                                                      hour: hour, minute: minute))!
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = .current
        return formatter.string(from: date)
    }

    private func auditEveryPage(name: String, at now: String, extra: [String]) throws {
        // Texts by their place on the page, not by their label.
        var seen = Set<Int>()
        var auditedInFull = Set<Int>()
        for page in 1...10 {
            let app = launch(now: now, extra: extra)
            // Content starts below the status bar, where the title sits before scrolling.
            let contentTop = app.staticTexts["Austin, TX"].frame.minY
            for _ in 1..<page { dragUp(app) }
            let reachedFooter = try audit(app, name: "\(name)-\(page)", contentTop: contentTop,
                                          seen: &seen, auditedInFull: &auditedInFull)
            app.terminate()
            if reachedFooter {
                XCTAssertEqual(seen.subtracting(auditedInFull), [], "every text was audited wholly on screen")
                return
            }
        }
        XCTFail("never reached the footer")
    }

    private func launch(now: String, extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-mockWeather", "-mockScenario", "high", "-seedLocation", "Austin", "-mockSensor",
                               "-skipOnboarding", "-debugNow", now, "-disableAnimations"] + extra
        app.launch()
        XCTAssertTrue(app.staticTexts["riskDetail"].waitForExistence(timeout: 20), "Today shows the forecast")
        XCTAssertTrue(app.staticTexts["Austin, TX"].exists)
        // Let the chart finish drawing in.
        Thread.sleep(forTimeInterval: 1.5)
        return app
    }

    /// About 60% of the screen, dragged clear of the chart and buttons and held at the end
    /// so it doesn't coast: consecutive pages overlap.
    private func dragUp(_ app: XCUIApplication) {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: 0.8))
            .press(forDuration: 0.1,
                   thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: 0.2)),
                   withVelocity: .slow, thenHoldForDuration: 0.3)
        waitUntilStill(app.staticTexts["Pressure"])
    }

    /// Screenshots and audits the current position; returns whether the footer is in view.
    private func audit(_ app: XCUIApplication, name: String, contentTop: CGFloat,
                       seen: inout Set<Int>, auditedInFull: inout Set<Int>) throws -> Bool {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)

        let logButton = app.buttons["logHeadache"]
        let scrollView = app.scrollViews.firstMatch
        let footer = app.staticTexts["Sample data"]

        // Wholly on screen: below the status bar and above the Log button's fade.
        let bottom = logButton.frame.minY - 14
        let viewport = CGRect(x: 0, y: contentTop, width: app.frame.width, height: bottom - contentTop)
        // The footer counts as reached only once it clears the Log button's fade: below it, it
        // is hittable yet not wholly shown.
        let reachedFooter = footer.exists && viewport.contains(footer.frame)
        var inFull = Set<String>()
        var partlyShown = Set<String>()
        for (index, text) in scrollView.staticTexts.allElementsBoundByIndex.enumerated()
        where !text.label.isEmpty {
            seen.insert(index)
            if viewport.contains(text.frame) {
                inFull.insert(text.label)
                auditedInFull.insert(index)
            } else if viewport.intersects(text.frame) {
                partlyShown.insert(text.label)
            }
        }

        try app.performAccessibilityAudit { issue in
            let excused = Self.excuses(issue, viewport: viewport, inFull: inFull, partlyShown: partlyShown,
                                       scrollView: scrollView, logButton: logButton)
            if excused {
                let element = issue.element.map { "\"\($0.label)\" \($0.frame)" } ?? "no element"
                print("AUDIT EXCUSED \(name): \(issue.detailedDescription) | \(element)")
            }
            return excused
        }
        return reachedFooter
    }

    /// Which audit findings are not the app's fault; everything else fails the test.
    private static func excuses(_ issue: XCUIAccessibilityAuditIssue, viewport: CGRect, inFull: Set<String>,
                                partlyShown: Set<String>, scrollView: XCUIElement, logButton: XCUIElement) -> Bool {
        switch issue.auditType {
        case .contrast, .textClipped:
            guard let element = issue.element else {
                // To check text that is half under an edge, the audit scrolls it into view
                // itself and can't always name it afterwards. Such unnamed findings are
                // excused only on a page where some text really is half under an edge.
                return !partlyShown.isEmpty
            }
            // Pinned elements, such as the Log button, never scroll under an edge, so their
            // findings are always reported.
            guard isScrollContent(element, in: scrollView) else { return false }
            // Text scrolling past the status bar's scroll edge or the Log button's fade is
            // deliberately faded, and the audit scrolls half-shown text partly under the
            // status bar itself, then reports the fade. Text wholly on screen is never
            // excused; text half under an edge at rest is; other scroll content only if the
            // audit found it outside the visible area. The coverage check makes sure every
            // text was audited wholly on screen on some page.
            if inFull.contains(element.label) { return false }
            if partlyShown.contains(element.label) { return true }
            return !viewport.contains(element.frame)
        case .dynamicType:
            // The pinned Log button stops growing at the first accessibility size so it
            // can't cover the screen, and shows the Large Content Viewer on long press
            // instead, as system bars do. Only findings inside that button are excused.
            guard let element = issue.element, logButton.exists else { return false }
            return !isScrollContent(element, in: scrollView) && logButton.frame.contains(element.frame)
        default:
            return false
        }
    }

    /// Whether the scroll view holds an element with this label at this same frame, both read
    /// now. Anything else (the pinned Log button, or a node the scroll view doesn't expose)
    /// isn't scroll content.
    private static func isScrollContent(_ element: XCUIElement, in scrollView: XCUIElement) -> Bool {
        guard element.exists else { return false }
        let frame = element.frame
        return scrollView.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", element.label))
            .allElementsBoundByIndex
            .contains { $0.frame == frame }
    }

    /// Waits until an element holds the same frame twice in a row.
    private func waitUntilStill(_ element: XCUIElement) {
        var last = element.frame
        for _ in 0..<20 {
            Thread.sleep(forTimeInterval: 0.3)
            let now = element.frame
            if now == last { return }
            last = now
        }
    }
}
