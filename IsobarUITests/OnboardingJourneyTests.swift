import XCTest
import StoreKitTest

/// First launch end to end, as in the plan's Step 1: onboarding → location permission →
/// alerts permission → paywall → StoreKit test purchase → Pro on Today (48-hour chart,
/// threshold row). Each page is attached as a screenshot. Needs a fresh install (`simctl
/// uninstall`) and a simulated location (`simctl location … set`); answers the system
/// permission alerts itself.
@MainActor
final class OnboardingJourneyTests: XCTestCase {
    private var session: SKTestSession!

    override func setUp() async throws {
        continueAfterFailure = false
        // On a fresh install StoreKit testing can't configure the app until it has launched
        // once (SKServiceErrorDomain 2). The warm-up launch must not reach StoreKit itself
        // (-noStoreKit): that process would be bound to the App Store sandbox and ask for an
        // Apple Account sign-in.
        let warmUp = XCUIApplication()
        warmUp.launchArguments = ["-mockWeather", "-resetOnboarding", "-noStoreKit"]
        warmUp.launch()
        warmUp.terminate()
        session = try SKTestSession(configurationFileNamed: "Isobar")
        session.resetToDefaultState()
        session.disableDialogs = true
        session.clearTransactions()
    }

    func testFirstLaunchToPro() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-mockWeather", "-mockScenario", "high", "-resetOnboarding", "-disableAnimations"]
        app.launch()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

        XCTAssertTrue(app.staticTexts["onboardingTitle"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["disclaimer"].exists)
        snap(app, "1-welcome")
        app.buttons["onboardingContinue"].tap()

        XCTAssertTrue(app.staticTexts["onboardingKindsTitle"].waitForExistence(timeout: 5))
        app.buttons["onboardingKind-migraine"].tap()
        app.buttons["onboardingKind-sinus"].tap()
        XCTAssertTrue(app.buttons["onboardingKind-migraine"].isSelected)
        snap(app, "2-kinds")
        app.buttons["onboardingContinue"].tap()

        XCTAssertTrue(app.staticTexts["onboardingLocationTitle"].waitForExistence(timeout: 5))
        snap(app, "3-location")
        app.buttons["allowLocation"].tap()
        // System alerts follow the simulator's language, so their buttons are picked by place:
        // Allow Once, Allow While Using App, Don't Allow.
        let locationAlert = springboard.alerts.firstMatch
        XCTAssertTrue(locationAlert.waitForExistence(timeout: 10), "the location permission alert")
        XCTAssertEqual(locationAlert.buttons.count, 3)
        locationAlert.buttons.element(boundBy: 1).tap()

        XCTAssertTrue(app.staticTexts["onboardingAlertsTitle"].waitForExistence(timeout: 30))
        snap(app, "4-alerts")
        app.buttons["turnOnAlerts"].tap()
        // Don't Allow, Allow.
        let notificationAlert = springboard.alerts.firstMatch
        XCTAssertTrue(notificationAlert.waitForExistence(timeout: 10), "the notification permission alert")
        XCTAssertEqual(notificationAlert.buttons.count, 2)
        notificationAlert.buttons.element(boundBy: 1).tap()

        XCTAssertTrue(app.buttons["plan-yearly"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["plan-yearly"].isSelected, "yearly is selected by default")
        XCTAssertTrue(app.staticTexts["7 days free, then $19.99/year"].exists || app.buttons["plan-yearly"].label.contains("7 days free, then $19.99/year"))
        snap(app, "5-paywall")
        app.buttons["purchase"].tap()

        // The purchase dismisses the paywall and ends onboarding; Today turns Pro.
        let chartRange = app.staticTexts["48 hours ahead, 7 days back"]
        XCTAssertTrue(chartRange.waitForExistence(timeout: 30), "Today shows the 48-hour chart")
        XCTAssertFalse(app.buttons["plan-yearly"].exists)
        Thread.sleep(forTimeInterval: 1.5)
        snap(app, "6-today-pro")
        app.swipeUp(velocity: .slow)
        Thread.sleep(forTimeInterval: 0.8)
        snap(app, "7-today-pro-threshold")

        // Relaunch: onboarding stays done and the first chosen kind starts the log sheet.
        app.terminate()
        app.launchArguments = ["-mockWeather", "-mockScenario", "high", "-disableAnimations"]
        app.launch()
        XCTAssertTrue(app.buttons["logHeadache"].waitForExistence(timeout: 20))
        XCTAssertFalse(app.staticTexts["onboardingTitle"].exists)
        app.buttons["logHeadache"].tap()
        XCTAssertTrue(app.buttons["kind-migraine"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["kind-migraine"].isSelected)
    }

    private func snap(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
