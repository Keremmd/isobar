import XCTest

/// Accessibility Inspector's audit, run on every scroll position of Today with the mock
/// High scenario, at the default text size and at AX3. Each position is attached as a
/// screenshot ("default-1", "ax3-1", …).
///
/// Each page is a fresh launch scrolled from the top: an audit scrolls half-shown text into
/// view by itself, and afterwards the scroll view stops answering synthesized drags.
@MainActor
final class AccessibilityAuditTests: XCTestCase {
    override func setUp() async throws {
        continueAfterFailure = false
    }

    func testAccessibilityAuditDefault() throws {
        try auditEveryPage(name: "default", extra: [])
    }

    func testAccessibilityAuditAX3() throws {
        try auditEveryPage(name: "ax3",
                           extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
    }

    private func auditEveryPage(name: String, extra: [String]) throws {
        // Texts by their place on the page: labels like "High risk from 9 AM" can change
        // between launches when the hour turns.
        var seen = Set<Int>()
        var auditedInFull = Set<Int>()
        for page in 1...10 {
            let app = launch(extra: extra)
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

    private func launch(extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-mockWeather", "-mockScenario", "high", "-seedLocation", "Austin", "-mockSensor",
                               "-skipOnboarding"] + extra
        app.launch()
        XCTAssertTrue(app.staticTexts["Austin, TX"].waitForExistence(timeout: 20), "Today shows the forecast")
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
        let reachedFooter = footer.exists && footer.isHittable

        // Wholly on screen: below the status bar and above the Log button's fade.
        let bottom = logButton.frame.minY - 14
        let viewport = CGRect(x: 0, y: contentTop, width: app.frame.width, height: bottom - contentTop)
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
