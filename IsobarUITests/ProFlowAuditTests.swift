import XCTest
import StoreKitTest

/// Accessibility Inspector's audit on the paywall, Settings (free and Pro) and the first
/// onboarding page, at the default size and at AX3. Screens taller than the display are
/// audited page by page down to the end.
///
/// The audit also measures text outside the viewport, under the status bar or the sheet's top
/// edge, or hidden behind the pinned buttons, and reports a contrast failure there. One
/// excuse exists, and only for contrast:
/// - the finding names an element, and it is keyed to the smallest element with an
///   accessibility identifier that contains it at rest (never to its label; the audit
///   scrolls before it reports, so its frame is moved back by the scroll content's move);
/// - that identifier is in `measured`, whose comments give the contrast measured from a
///   settled `-disableAnimations` screenshot;
/// - the flagged text was not wholly inside the viewport at rest on that page;
/// - on some page the same text lies wholly inside the viewport, and its pixels measured
///   from that page's screenshot reach 4.5:1 (asserted every run).
/// Everything else fails: unnamed findings, clipping, any other type, and any finding on
/// text that was wholly on screen.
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

    func testPaywallDefault() throws { try audit("paywall", scroll: "paywallScroll", anchor: "paywallTitle", sheet: "paywall", waitFor: "plan-yearly", extra: []) }
    func testPaywallAX3() throws { try audit("paywall", scroll: "paywallScroll", anchor: "paywallTitle", sheet: "paywall", waitFor: "plan-yearly", extra: Self.ax3) }
    func testSettingsDefault() throws { try audit("settings", scroll: "settingsScroll", anchor: "section-units", sheet: "settings", waitFor: "settingsTitle", extra: []) }
    func testSettingsAX3() throws { try audit("settings", scroll: "settingsScroll", anchor: "section-units", sheet: "settings", waitFor: "settingsTitle", extra: Self.ax3) }
    func testSettingsProDefault() throws {
        try audit("settings-pro", scroll: "settingsScroll", anchor: "section-units", sheet: "settings", waitFor: "settingsTitle", extra: ["-debugPro"])
    }
    func testOnboardingWelcomeDefault() throws {
        try audit("onboarding", scroll: "onboardingScroll", anchor: "onboardingTitle", sheet: nil, waitFor: "onboardingTitle", extra: [])
    }
    func testOnboardingWelcomeAX3() throws {
        try audit("onboarding", scroll: "onboardingScroll", anchor: "onboardingTitle", sheet: nil, waitFor: "onboardingTitle", extra: Self.ax3)
    }

    /// Identifiers whose text may be excused at an edge, with the lowest contrast measured over
    /// the element from settled `-disableAnimations` screenshots (default and AX3) where it lies
    /// wholly on screen: the commonest colour against the pixel farthest from it. Each run
    /// measures the flagged text itself again and requires 4.5:1.
    /// Inks: primary (232,237,242), secondary (143,156,171), brass accent; backgrounds: the
    /// sheet (11,18,26) and the raised surface (18,27,37).
    private static let measured: [String: Double] = [
        // Settings
        "section-units": 6.83, "section-alerts": 6.83, "section-location": 6.83,    // secondary ink on the sheet
        "section-pro": 6.83, "section-about": 6.83,
        "unit-hPa": 16.21, "unit-mb": 16.21, "unit-inHg": 16.21, "unit-mmHg": 16.21, // ink on a chip
        "alertsToggle": 14.86,         // ink on the surface; its detail line, secondary ink: 6.26
        "alertsPermission": 14.86,     // "Turn on alerts" / "Open Settings": ink on the surface, as getPro
        "alertsPermissionNote": 14.86, // "Notifications are off for Isobar.": ink on the surface
        "leadTimeTitle": 14.86,        // ink on the surface
        "lead-1": 16.21, "lead-3": 16.21, "lead-6": 16.21,                           // ink on a chip
        "quietTitle": 14.86,           // ink on the surface
        "quietDetail": 6.26,           // secondary ink on the surface
        "quietStart": 16.21, "quietEnd": 16.21,                                      // ink on a capsule
        "morningSummary": 14.86,       // ink on the surface
        "placeName": 14.86,            // ink on the surface
        "currentLocation": 14.86, "searchCity": 14.86,                               // ink on a quiet button
        "getPro": 14.86, "manageSubscription": 14.86,                                // ink on the surface
        "restore": 11.59,              // brass link on the sheet (paywall); 14.86 as a Settings row
        "privacy": 11.59, "terms": 11.59,                                            // same
        "disclaimer": 6.83, "version": 6.83,                                         // secondary ink on the sheet
        // Paywall
        "paywallTitle": 16.21,         // ink on the sheet
        "benefit-1": 16.21, "benefit-2": 16.21, "benefit-3": 16.21, "benefit-4": 16.21, // ink on the sheet
        "paywallLearning": 6.83, "paywallRenewal": 6.83,                             // secondary ink on the sheet
        "plan-yearly": 14.86,          // ink on the surface; the unselected plan's price line: 6.26
        "plan-monthly": 14.86,
        // Onboarding
        "onboardingTitle": 16.21,      // ink on the background
        "onboardingBody": 6.83,        // secondary ink on the background
    ]

    /// `TEST_RUNNER_AUDIT_MEASURE=1 xcodebuild test …` prints the contrast of every identified
    /// element wholly on screen ("AUDIT MEASURE"), and lets the table check pass, to fill
    /// `measured`. Never set in normal runs.
    private static let calibrating = ProcessInfo.processInfo.environment["AUDIT_MEASURE"] != nil

    private static let ax3 = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
    /// The status bar and the home indicator.
    private static let topEdge: CGFloat = 62
    private static let bottomEdge: CGFloat = 34
    /// Containers too broad to name a text.
    private static let broad: Set<String> = ["paywallScroll", "settingsScroll", "onboardingScroll"]
    private static let minimumContrast = 4.5

    /// One page at rest: what was wholly on screen and where each identified element sat.
    private struct Page {
        let number: Int
        let viewport: CGRect
        let frames: [String: CGRect]
        let image: CGImage
        let pointsToPixels: CGFloat
    }

    /// A finding excused at an edge, to be measured where its text lies wholly on screen.
    private struct Excuse {
        let id: String
        let page: Int
        let text: CGRect
        let label: String
    }

    /// `sheet` nil launches into onboarding instead of Today. Each page is a fresh launch dragged
    /// from the top: after an audit the scroll view stops answering synthesized drags.
    private func audit(_ name: String, scroll: String, anchor anchorID: String, sheet: String?, waitFor: String,
                       extra: [String]) throws {
        let size = extra.contains { $0.contains("Accessibility") } ? "ax3" : "default"
        var pages: [Page] = []
        var excuses: [Excuse] = []
        var previous: [String: CGRect]?
        for number in 1...16 {
            let app = launch(sheet: sheet, waitFor: waitFor, extra: extra)
            // The sheet's own scroll view, not Today's behind it.
            let scrollView = app.scrollViews[scroll]
            XCTAssertTrue(scrollView.waitForExistence(timeout: 5))
            for _ in 1..<number { dragUp(app) }
            let viewport = Self.viewport(app, scrollView: scrollView)
            // Where each element sits at rest on this page, before the audit runs.
            let tree = try app.snapshot()
            var frames: [String: CGRect] = [:]
            Self.collectFrames(tree, into: &frames)
            if frames == previous {
                app.terminate()
                break      // the drag no longer moves: the end was audited on the last page
            }
            previous = frames
            let screenshot = app.screenshot()
            let shot = XCTAttachment(screenshot: screenshot)
            shot.name = "\(name)-\(size)-\(number)"
            shot.lifetime = .keepAlways
            add(shot)
            let image = try XCTUnwrap(screenshot.image.cgImage)
            let page = Page(number: number, viewport: viewport, frames: frames, image: image,
                            pointsToPixels: CGFloat(image.width) / app.frame.width)
            pages.append(page)
            if Self.calibrating {
                for (id, frame) in frames.sorted(by: { $0.key < $1.key }) where viewport.contains(frame) {
                    let ratio = Self.contrast(image, rect: frame, scale: page.pointsToPixels)
                    print(String(format: "AUDIT MEASURE %@-%@-%d: id=%@ %.2f:1", name, size, number, id, ratio))
                }
            }
            let tag = "\(name)-\(size)-\(number)"
            // An element of the scroll content, to tell how far the audit scrolled it.
            let anchor = app.descendants(matching: .any)[anchorID]
            let anchorAtRest = try XCTUnwrap(frames[anchorID], "\(anchorID) has a frame at rest")
            try Self.performAudit(app) { issue in
                // The audit scrolls text into view before it reports it: move the frame back by
                // the scroll content's own move (the anchor, read at the same moment).
                let found = issue.element.map { element -> (label: String, frame: CGRect) in
                    let now = element.frame, anchorNow = anchor.frame
                    return (element.label, now.offsetBy(dx: anchorAtRest.minX - anchorNow.minX,
                                                        dy: anchorAtRest.minY - anchorNow.minY))
                }
                let element = found.map { "\"\($0.label)\" at rest \($0.frame)" } ?? "no element"
                guard issue.auditType == .contrast, let found else {
                    print("AUDIT ISSUE \(tag): \(issue.compactDescription) | \(element)")
                    return false
                }
                guard let id = Self.owner(of: found.frame, in: frames) else {
                    print("AUDIT ISSUE (no identified element) \(tag): \(issue.compactDescription) | \(element)")
                    return false
                }
                guard !viewport.contains(found.frame) else {
                    print("AUDIT ISSUE (wholly on screen) \(tag): \(issue.compactDescription) | id=\(id) \(element)")
                    return false
                }
                guard Self.calibrating || (Self.measured[id] ?? 0) >= Self.minimumContrast else {
                    print("AUDIT ISSUE (not in the measured table) \(tag): \(issue.compactDescription) | id=\(id) \(element)")
                    return false
                }
                excuses.append(Excuse(id: id, page: number, text: found.frame, label: found.label))
                return true
            }
            app.terminate()
            XCTAssertLessThan(number, 16, "reached the end of the screen")
        }
        // Every excused text, measured where it lies wholly on screen.
        for excuse in excuses {
            let at = pages.first { $0.number == excuse.page }!
            let container = at.frames[excuse.id]!
            let settled = pages.lazy.compactMap { page -> (Page, CGRect)? in
                guard let frame = page.frames[excuse.id] else { return nil }
                let text = excuse.text.offsetBy(dx: frame.minX - container.minX, dy: frame.minY - container.minY)
                return page.viewport.contains(text) ? (page, text) : nil
            }.first
            guard let (page, text) = settled else {
                XCTFail("\(name)-\(size): \"\(excuse.label)\" (id=\(excuse.id)) excused on page \(excuse.page) is never wholly on screen")
                continue
            }
            let ratio = Self.contrast(page.image, rect: text, scale: page.pointsToPixels)
            print(String(format: "AUDIT EXCUSED %@-%@-%d: contrast | id=%@ \"%@\" | measured %.2f:1 on page %d",
                         name, size, excuse.page, excuse.id, excuse.label, ratio, page.number))
            XCTAssertGreaterThanOrEqual(ratio, Self.minimumContrast,
                                        "\(name)-\(size): \"\(excuse.label)\" (id=\(excuse.id)) measured \(ratio):1")
        }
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

    /// Every identified element's frame at rest (the first one for a repeated identifier).
    private static func collectFrames(_ snapshot: any XCUIElementSnapshot, into frames: inout [String: CGRect]) {
        if !snapshot.identifier.isEmpty, !broad.contains(snapshot.identifier), frames[snapshot.identifier] == nil {
            frames[snapshot.identifier] = snapshot.frame
        }
        for child in snapshot.children { collectFrames(child, into: &frames) }
    }

    /// The smallest identified element that contains `frame` at rest.
    private static func owner(of frame: CGRect, in frames: [String: CGRect]) -> String? {
        let slack = frame.insetBy(dx: 0.5, dy: 0.5)
        return frames.filter { $0.value.contains(slack) }
            .min { $0.value.width * $0.value.height < $1.value.width * $1.value.height }?.key
    }

    /// WCAG contrast between the background (the commonest colour in `rect`) and the pixel
    /// farthest from it in luminance (the ink), read from a settled screenshot.
    private static func contrast(_ image: CGImage, rect: CGRect, scale: CGFloat) -> Double {
        let pixels = CGRect(x: rect.minX * scale, y: rect.minY * scale, width: rect.width * scale,
                            height: rect.height * scale).integral
            .intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let crop = image.cropping(to: pixels), crop.width > 0, crop.height > 0 else { return 0 }
        let width = crop.width, height = crop.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let drawn: Bool = bytes.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(crop, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return 0 }
        func channel(_ value: UInt8) -> Double {
            let c = Double(value) / 255
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        var luminances: [Double] = []
        luminances.reserveCapacity(width * height)
        var counts: [Int: Int] = [:]
        for i in stride(from: 0, to: bytes.count, by: 4) {
            let l = 0.2126 * channel(bytes[i]) + 0.7152 * channel(bytes[i + 1]) + 0.0722 * channel(bytes[i + 2])
            luminances.append(l)
            counts[Int(l * 1000), default: 0] += 1
        }
        let background = Double(counts.max { $0.value < $1.value }!.key) / 1000
        let ink = luminances.max { abs($0 - background) < abs($1 - background) }!
        return (max(ink, background) + 0.05) / (min(ink, background) + 0.05)
    }
}
