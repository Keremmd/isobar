import XCTest
import IsobarCore
import SwiftData
@testable import Isobar

final class SnapshotStoreTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("isobar-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private func makeSnapshot() -> ForecastSnapshot {
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        let cell = LocationCell(latitude: 40.71, longitude: -74.01)
        return ForecastSnapshot(
            fetchedAt: t,
            cell: cell,
            placeName: "New York",
            series: [PressurePoint(date: t, hPa: 1013.2, segment: 0)],
            currentHPa: 1013.2,
            headline: Headline(level: .moderate, start: t, drop12: -4.5),
            windows: [RiskWindow(id: "w1", start: t, end: t.addingTimeInterval(3600), peak: .high, maxDrop12: -6)],
            personalThreshold: 5.5)
    }

    func testRoundTrip() {
        let store = SnapshotStore(directory: dir)
        let snap = makeSnapshot()
        let fire = Date(timeIntervalSince1970: 1_800_003_600)
        store.snapshot = snap
        store.unit = .hPa
        store.isPro = true
        store.scheduledAlerts = ["isobar.window.w1": fire]
        store.location = StoredLocation(cell: snap.cell, placeName: "New York", isManual: true)
        store.headacheKinds = ["migraine"]

        let reread = SnapshotStore(directory: dir)
        XCTAssertEqual(reread.snapshot, snap)
        XCTAssertEqual(reread.unit, .hPa)
        XCTAssertTrue(reread.isPro)
        XCTAssertEqual(reread.scheduledAlerts, ["isobar.window.w1": fire])
        XCTAssertEqual(reread.location?.isManual, true)
        XCTAssertEqual(reread.headacheKinds, ["migraine"])
    }

    func testNonDefaultAlertSettingsRoundTrip() {
        let store = SnapshotStore(directory: dir)
        var s = AlertSettings()
        s.enabled = false
        s.leadHours = 6
        s.quietStartHour = 23
        s.quietEndHour = 6
        s.minimum = .moderate
        s.morningSummaryHour = 8
        store.alertSettings = s
        store.budget = CallBudget(day: "2027-01-05", count: 7)
        let reread = SnapshotStore(directory: dir)
        XCTAssertEqual(reread.alertSettings, s)
        XCTAssertEqual(reread.budget, CallBudget(day: "2027-01-05", count: 7))
    }

    func testDefaults() {
        let store = SnapshotStore(directory: dir)
        XCTAssertNil(store.snapshot)
        XCTAssertNil(store.location)
        XCTAssertEqual(store.unit, .inHg)
        XCTAssertFalse(store.isPro)
        XCTAssertEqual(store.alertSettings, AlertSettings())
        XCTAssertTrue(store.scheduledAlerts.isEmpty)
        XCTAssertEqual(store.budget, CallBudget())
        XCTAssertFalse(store.onboardingDone)
        XCTAssertTrue(store.headacheKinds.isEmpty)
    }

    func testUpdateIsAtomicAcrossThreads() {
        let store = SnapshotStore(directory: dir)
        DispatchQueue.concurrentPerform(iterations: 50) { i in
            store.update { fields in
                fields.budget.count += 1
                fields.scheduledAlerts["isobar.window.\(i)"] = Date(timeIntervalSince1970: Double(i))
            }
        }
        XCTAssertEqual(store.budget.count, 50)
        XCTAssertEqual(store.scheduledAlerts.count, 50)
    }

    func testUpdateReturnsBodyResultAndLeavesOtherKeys() {
        let store = SnapshotStore(directory: dir)
        store.unit = .mmHg
        let result = store.update { fields -> Int in
            fields.isPro = true
            return 7
        }
        XCTAssertEqual(result, 7)
        XCTAssertTrue(store.isPro)
        XCTAssertEqual(store.unit, .mmHg)
    }

    func testInMemoryModelContainerSampleKeyUnique() throws {
        let container = try SharedModelContainer.make(inMemory: true)
        let ctx = ModelContext(container)
        let d = Date(timeIntervalSince1970: 1_800_000_000)
        ctx.insert(PressureSample(date: d, hPa: 1010, segment: 0, latitude: 1.5, longitude: 2.5, source: "forecast"))
        ctx.insert(PressureSample(date: d.addingTimeInterval(60), hPa: 1011, segment: 0, latitude: 1.5, longitude: 2.5, source: "history"))
        try ctx.save()
        let all = try ctx.fetch(FetchDescriptor<PressureSample>())
        XCTAssertEqual(all.count, 1)
        XCTAssertEqual(all.first?.key, "1.5,2.5,\(Int(d.timeIntervalSince1970 / 3600))")
    }
}
