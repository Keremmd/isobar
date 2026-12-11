import XCTest
import SwiftData
import IsobarCore
@testable import Isobar

/// `-debugNow`: the pinned clock UI tests and screenshots use, and the clean slate it starts from.
@MainActor
final class DebugLaunchTests: XCTestCase {
    private var dir: URL!
    /// Kept alive for the whole test, so the context's models stay valid.
    private var container: ModelContainer!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("isobar-debug-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        container = try SharedModelContainer.make(inMemory: true)
    }

    override func tearDownWithError() throws {
        container = nil
        try? FileManager.default.removeItem(at: dir)
    }

    func testPinnedNowParsesAnISODateWithItsOffset() {
        let pinned = DebugLaunch.pinnedNow(arguments: ["Isobar", "-debugNow", "2026-12-09T08:00:00+03:00", "-mockWeather"])
        XCTAssertEqual(pinned, Date(timeIntervalSince1970: 1_796_792_400))
    }

    func testPinnedNowIsNilWithoutAValidDate() {
        XCTAssertNil(DebugLaunch.pinnedNow(arguments: ["Isobar", "-mockWeather"]))
        XCTAssertNil(DebugLaunch.pinnedNow(arguments: ["Isobar", "-debugNow"]))
        XCTAssertNil(DebugLaunch.pinnedNow(arguments: ["Isobar", "-debugNow", "tomorrow"]))
    }

    /// A pinned clock drops what was cached under another clock, and keeps the user's choices.
    func testClearingForAPinnedClockKeepsSettingsAndLocation() throws {
        let store = SnapshotStore(directory: dir)
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        let cell = LocationCell(latitude: 30.27, longitude: -97.74)
        store.snapshot = ForecastSnapshot(fetchedAt: t, cell: cell, placeName: "Austin, TX",
                                          series: [PressurePoint(date: t, hPa: 1013, segment: 0)], currentHPa: 1013,
                                          headline: Headline(level: .low, start: nil, drop12: 0), windows: [],
                                          personalThreshold: nil)
        store.location = StoredLocation(cell: cell, placeName: "Austin, TX", isManual: true)
        store.unit = .hPa
        store.scheduledAlerts = ["isobar.window.w1": t]
        var budget = CallBudget()
        budget.record(now: t, calendar: .current)
        store.budget = budget
        let context = container.mainContext
        context.insert(HeadacheEntry(date: t, severity: 2, cell: cell))
        try PressureHistory(context: context).upsert([(t, 1013)], cell: cell, segment: 0, source: "forecast")
        try context.save()

        DebugLaunch.clearForPinnedClock(store: store, context: context)

        XCTAssertNil(store.snapshot)
        XCTAssertEqual(store.scheduledAlerts, [:])
        XCTAssertEqual(store.budget, CallBudget())
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<HeadacheEntry>()), 0)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<PressureSample>()), 0)
        XCTAssertEqual(store.location?.cell, cell)
        XCTAssertEqual(store.unit, .hPa)
    }
}
