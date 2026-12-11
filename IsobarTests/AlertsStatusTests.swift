import XCTest
import SwiftData
import UserNotifications
import IsobarCore
@testable import Isobar

/// The Settings alerts switch shows what iOS allows, not only the stored choice.
@MainActor
final class AlertsStatusTests: XCTestCase {
    private var dir: URL!
    private var store: SnapshotStore!
    private var container: ModelContainer!

    override func setUp() async throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("isobar-alerts-\(UUID().uuidString)")
        store = SnapshotStore(directory: dir)
        container = try SharedModelContainer.make(inMemory: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private func makeCoordinator(_ notifier: FakeNotifier) -> RefreshCoordinator {
        RefreshCoordinator(source: FakeWeatherSource(), store: store, modelContainer: container, notifier: notifier)
    }

    // MARK: The switch

    func testTheSwitchIsOnOnlyWhenNotificationsAreAllowed() {
        XCTAssertEqual(AlertsStatus(enabled: true, authorization: .allowed), .on)
        XCTAssertEqual(AlertsStatus(enabled: false, authorization: .allowed), .off)
        XCTAssertEqual(AlertsStatus(enabled: true, authorization: .notDetermined), .needsPermission)
        XCTAssertEqual(AlertsStatus(enabled: false, authorization: .notDetermined), .needsPermission)
        XCTAssertEqual(AlertsStatus(enabled: true, authorization: .denied), .blocked)
        XCTAssertEqual(AlertsStatus(enabled: false, authorization: .denied), .blocked)

        XCTAssertTrue(AlertsStatus.on.switchIsOn)
        for status in [AlertsStatus.off, .needsPermission, .blocked] {
            XCTAssertFalse(status.switchIsOn, "\(status) must not read as on")
        }
    }

    func testBeforeTheFirstReadTheSwitchShowsTheStoredChoice() {
        XCTAssertEqual(AlertsStatus(enabled: true, authorization: nil), .on)
        XCTAssertEqual(AlertsStatus(enabled: false, authorization: nil), .off)
    }

    func testEachUnreachableStateExplainsItselfAndOffersAWayOn() {
        XCTAssertNil(AlertsStatus.on.prompt)
        XCTAssertNil(AlertsStatus.off.prompt)
        XCTAssertEqual(AlertsStatus.needsPermission.prompt?.message, nil)
        XCTAssertEqual(AlertsStatus.needsPermission.prompt?.action, "Turn on alerts")
        XCTAssertEqual(AlertsStatus.blocked.prompt?.message, "Notifications are off for Isobar.")
        XCTAssertEqual(AlertsStatus.blocked.prompt?.action, "Open Settings")
    }

    func testSystemStatusesMapToThreeStates() {
        XCTAssertEqual(UNNotificationScheduler.authorization(.authorized), .allowed)
        XCTAssertEqual(UNNotificationScheduler.authorization(.provisional), .allowed)
        XCTAssertEqual(UNNotificationScheduler.authorization(.ephemeral), .allowed)
        XCTAssertEqual(UNNotificationScheduler.authorization(.notDetermined), .notDetermined)
        XCTAssertEqual(UNNotificationScheduler.authorization(.denied), .denied)
    }

    // MARK: The coordinator reads it

    func testTheCoordinatorReadsTheRealStatus() async {
        let notifier = FakeNotifier(status: .notDetermined)
        let coordinator = makeCoordinator(notifier)
        XCTAssertNil(coordinator.alertAuthorization, "unknown until read")

        await coordinator.updateAlertAuthorization()
        XCTAssertEqual(coordinator.alertAuthorization, .notDetermined)

        notifier.status.withLock { $0 = .denied }   // turned off in the Settings app
        await coordinator.updateAlertAuthorization()
        XCTAssertEqual(coordinator.alertAuthorization, .denied)

        notifier.status.withLock { $0 = .allowed }
        await coordinator.updateAlertAuthorization()
        XCTAssertEqual(coordinator.alertAuthorization, .allowed)
    }

    func testAnswerToThePromptUpdatesTheStatus() async {
        let granting = makeCoordinator(FakeNotifier(grants: true))
        await granting.requestAlertPermission()
        XCTAssertEqual(granting.alertAuthorization, .allowed)

        let denying = makeCoordinator(FakeNotifier(grants: false))
        await denying.requestAlertPermission()
        XCTAssertEqual(denying.alertAuthorization, .denied)
    }

    func testTheStatusIsKnownWhenTheAnswerIsReported() async {
        let coordinator = makeCoordinator(FakeNotifier(grants: false))
        var seen: AlertAuthorization?
        await coordinator.requestAlertPermission { _ in seen = coordinator.alertAuthorization }
        XCTAssertEqual(seen, .denied, "Settings redraws from the new status as soon as it is answered")
    }
}
