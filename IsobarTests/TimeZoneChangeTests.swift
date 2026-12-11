import XCTest
import SwiftData
import UserNotifications
import IsobarCore
@testable import Isobar

/// A process that outlives a time-zone change (suspended across a flight, reused by a
/// background launch) plans in the new zone, and a planned alert keeps its instant.
@MainActor
final class TimeZoneChangeTests: XCTestCase {
    private var dir: URL!
    private var store: SnapshotStore!
    private var container: ModelContainer!
    private var savedZone: TimeZone!

    private let chicago = TimeZone(identifier: "America/Chicago")!
    private let tokyo = TimeZone(identifier: "Asia/Tokyo")!

    override func setUp() async throws {
        savedZone = NSTimeZone.default
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("isobar-zone-\(UUID().uuidString)")
        store = SnapshotStore(directory: dir)
        container = try SharedModelContainer.make(inMemory: true)
    }

    override func tearDown() async throws {
        NSTimeZone.default = savedZone
        try? FileManager.default.removeItem(at: dir)
    }

    func testQuietHoursFollowTheZoneTheDeviceIsInNow() async throws {
        NSTimeZone.default = chicago
        // 2027-01-05 10:00 Chicago. A High drop from tomorrow 12:00 Chicago (18:00 UTC).
        let now = Date(timeIntervalSince1970: 1_799_164_800)
        let start = now.addingTimeInterval(26 * 3600)
        let source = FakeWeatherSource()
        source.set { $0.pressure = { t in 1016 - 7 * min(max(t.timeIntervalSince(start) / 3600, 0), 10) / 10 } }
        store.location = StoredLocation(cell: LocationCell(latitude: 30.27, longitude: -97.74),
                                        placeName: "Austin, TX", isManual: true)
        let notifier = FakeNotifier()
        // The app's coordinator: no calendar injected.
        let coordinator = RefreshCoordinator(source: source, store: store, modelContainer: container,
                                             notifier: notifier, now: { now })

        await coordinator.refresh(reason: .userPull)
        let window = try XCTUnwrap(store.snapshot?.windows.first { $0.peak == .high })
        let inChicago = try XCTUnwrap(notifier.calls.current.last?.first)
        let leadTime = window.start.addingTimeInterval(-3 * 3600)
        XCTAssertEqual(inChicago.fireDate, leadTime, "3 h ahead; 13:00 in Chicago is outside quiet hours")

        // The same instant is 04:00 in Tokyo, inside 22:00–07:00: the alert moves to 07:00.
        var tokyoCalendar = Calendar(identifier: .gregorian)
        tokyoCalendar.timeZone = tokyo
        XCTAssertEqual(tokyoCalendar.component(.hour, from: leadTime), 4)
        let morning = try XCTUnwrap(tokyoCalendar.nextDate(after: leadTime, matching: DateComponents(hour: 7, minute: 0),
                                                           matchingPolicy: .nextTime))
        NSTimeZone.default = tokyo
        await coordinator.refresh(reason: .recompute)
        let inTokyo = try XCTUnwrap(notifier.calls.current.last?.first)
        XCTAssertEqual(inTokyo.fireDate, morning, "planned in the zone the device is in now")
    }

    func testATriggerFiresAtItsInstantInAnyZone() throws {
        NSTimeZone.default = chicago
        let fire = Date().addingTimeInterval(3 * 86_400).rounded(toSeconds: 60)
        let trigger = UNNotificationScheduler.trigger(for: fire)
        XCTAssertNotNil(trigger.dateComponents.timeZone, "the trigger carries its zone")
        XCTAssertEqual(trigger.nextTriggerDate(), fire)

        NSTimeZone.default = tokyo
        XCTAssertEqual(trigger.nextTriggerDate(), fire, "a zone change does not float the alert")
    }
}

private extension Date {
    func rounded(toSeconds step: TimeInterval) -> Date {
        Date(timeIntervalSince1970: (timeIntervalSince1970 / step).rounded(.down) * step)
    }
}
