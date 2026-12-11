import XCTest
import StoreKitTest

/// Accessibility Inspector's audit on the paywall, Settings (free and Pro) and the first
/// onboarding page, at the default size and at AX3. Screens taller than the display are
/// audited page by page down to the end. No finding is excused by its label: the
/// only excuse is contrast or clipping on text that was not wholly on screen at rest at that
/// scroll position (the audit scrolls it in and measures it under an edge), and every such
/// text must pass wholly on screen on some page.
@MainActor
final class ProFlowAuditTests: XCTestCase {
    private var session: SKTestSession!

    /// A fresh StoreKit test account: products from Isobar.storekit, no purchases, trial-eligible.
    override func setUp() async throws {
        continueAfterFailure = false
        session = try SKTestSession(configurationFileNamed: "Isobar")
        session.resetToDefaultState()
        session.disableDialogs = true
        session.clearTransactions()
    }

    func testPaywallDefault() throws { try audit("paywall", scroll: "paywallScroll", sheet: "paywall", waitFor: "plan-yearly", extra: []) }
    func testPaywallAX3() throws { try audit("paywall", scroll: "paywallScroll", sheet: "paywall", waitFor: "plan-yearly", extra: Self.ax3) }
    func testSettingsDefault() throws { try audit("settings", scroll: "settingsScroll", sheet: "settings", waitFor: "settingsTitle", extra: []) }
    func testSettingsAX3() throws { try audit("settings", scroll: "settingsScroll", sheet: "settings", waitFor: "settingsTitle", extra: Self.ax3) }
    func testSettingsProDefault() throws {
        try audit("settings-pro", scroll: "settingsScroll", sheet: "settings", waitFor: "settingsTitle", extra: ["-debugPro"])
    }
    func testOnboardingWelcomeDefault() throws {
        try audit("onboarding", scroll: "onboardingScroll", sheet: nil, waitFor: "onboardingTitle", extra: [])
    }
    func testOnboardingWelcomeAX3() throws {
        try audit("onboarding", scroll: "onboardingScroll", sheet: nil, waitFor: "onboardingTitle", extra: Self.ax3)
    }

    private static let ax3 = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
    /// The status bar and the home indicator.
    private static let topEdge: CGFloat = 62
    private static let bottomEdge: CGFloat = 34

    /// `sheet` nil launches into onboarding instead of Today. Each page is a fresh launch dragged
    /// from the top: after an audit the scroll view stops answering synthesized drags.
    private func audit(_ name: String, scroll: String, sheet: String?, waitFor: String, extra: [String]) throws {
        let size = extra.contains { $0.contains("Accessibility") } ? "ax3" : "default"
        var excused = Set<String>()
        var inFull = Set<String>()
        var previous: Set<String>?
        for page in 1...16 {
            let app = launch(sheet: sheet, waitFor: waitFor, extra: extra)
            // The sheet's own scroll view, not Today's behind it.
            let scrollView = app.scrollViews[scroll]
            XCTAssertTrue(scrollView.waitForExistence(timeout: 5))
            for _ in 1..<page { dragUp(app) }
            let viewport = Self.viewport(app, scrollView: scrollView)
            // Where each element sits at rest on this page, before the audit scrolls anything.
            let tree = try app.snapshot()
            let wholly = Self.labels(in: tree, within: viewport)
            let partly = Self.labels(in: tree, crossing: viewport)
            if wholly == previous {
                app.terminate()
                break      // the drag no longer moves: the end was audited on the last page
            }
            previous = wholly
            inFull.formUnion(wholly)
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "\(name)-\(size)-\(page)"
            shot.lifetime = .keepAlways
            add(shot)
            try Self.performAudit(app) { issue in
                let element = issue.element.map { "\"\($0.label)\" id=\($0.identifier) \($0.frame)" } ?? "no element"
                guard [.contrast, .textClipped].contains(issue.auditType) else {
                    print("AUDIT ISSUE \(name)-\(size)-\(page): \(issue.compactDescription) | \(element)")
                    return false
                }
                // Text half under an edge is scrolled in by the audit itself, which then can't
                // always name it: unnamed findings pass only on a page where some text really
                // is half under an edge at rest.
                guard let found = issue.element, !found.label.isEmpty else {
                    print("AUDIT \(partly.isEmpty ? "ISSUE" : "EXCUSED (unnamed, text half under an edge)") \(name)-\(size)-\(page): \(issue.compactDescription) | \(element)")
                    return !partly.isEmpty
                }
                // Named text that was not wholly on screen at rest: the audit scrolled it in and
                // measured it under the top or bottom edge.
                guard !wholly.contains(found.label) else {
                    print("AUDIT ISSUE \(name)-\(size)-\(page): \(issue.compactDescription) | \(element)")
                    return false
                }
                print("AUDIT EXCUSED (not wholly on screen) \(name)-\(size)-\(page): \(issue.compactDescription) | \(element)")
                excused.insert(found.label)
                return true
            }
            app.terminate()
            XCTAssertLessThan(page, 16, "reached the end of the screen")
        }
        XCTAssertEqual(excused.subtracting(inFull), [], "every text excused at an edge was audited wholly on screen")
    }

    private func launch(sheet: String?, waitFor: String, extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        let entry = sheet.map { ["-skipOnboarding", "-openSheet", $0] } ?? ["-resetOnboarding"]
        app.launchArguments = ["-mockWeather", "-mockScenario", "high", "-seedLocation", "Austin", "-mockSensor",
                               "-disableAnimations"] + entry + extra
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)[waitFor].waitForExistence(timeout: 20))
        return app
    }

    /// 30% of the screen, held at the end so it doesn't coast: a step shorter than the visible
    /// area less the tallest element, so every element lies wholly on screen on some page.
    /// Dragged in the right margin, clear of every button, chip and menu.
    private func dragUp(_ app: XCUIApplication) {
        // No press before the move: a held touch goes to the nearest button instead of scrolling.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.975, dy: 0.7))
            .press(forDuration: 0,
                   thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.975, dy: 0.4)),
                   withVelocity: .slow, thenHoldForDuration: 0.3)
        Thread.sleep(forTimeInterval: 0.4)
    }

    /// Scroll content is wholly visible only inside the scroll view, below the status bar, above
    /// the home indicator and above the pinned button's fade. Pinned elements never count as
    /// wholly visible, so the coverage check fails on any finding for them.
    private static func viewport(_ app: XCUIApplication, scrollView: XCUIElement) -> CGRect {
        let screen = app.frame
        let pinned = ["purchase", "onboardingContinue"].map { app.buttons[$0] }.first { $0.exists }
        let top = max(topEdge, scrollView.frame.minY)
        let bottom = min(screen.maxY - bottomEdge, scrollView.frame.maxY, (pinned?.frame.minY ?? .infinity) - 14)
        return CGRect(x: 0, y: top, width: screen.width, height: max(0, bottom - top))
    }

    /// The audit, tried once more if it times out (error -56) on a long AX3 page.
    private static func performAudit(_ app: XCUIApplication,
                                     _ handler: @escaping (XCUIAccessibilityAuditIssue) throws -> Bool) throws {
        do {
            try app.performAccessibilityAudit(handler)
        } catch let error as NSError where error.code == -56 {
            print("AUDIT timed out; running it once more")
            try app.performAccessibilityAudit(handler)
        }
    }

    /// Labels of the elements cut by an edge of `viewport`: partly inside, partly outside.
    private static func labels(in snapshot: any XCUIElementSnapshot, crossing viewport: CGRect) -> Set<String> {
        var found = Set<String>()
        if !snapshot.label.isEmpty, viewport.intersects(snapshot.frame), !viewport.contains(snapshot.frame) {
            found.insert(snapshot.label)
        }
        for child in snapshot.children { found.formUnion(labels(in: child, crossing: viewport)) }
        return found
    }

    /// Labels of the elements lying wholly inside `viewport`, read from one snapshot.
    private static func labels(in snapshot: any XCUIElementSnapshot, within viewport: CGRect) -> Set<String> {
        var found = Set<String>()
        if !snapshot.label.isEmpty, viewport.contains(snapshot.frame) { found.insert(snapshot.label) }
        for child in snapshot.children { found.formUnion(labels(in: child, within: viewport)) }
        return found
    }
}
