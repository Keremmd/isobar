import XCTest
import SwiftData
import IsobarCore
@testable import Isobar

@MainActor
final class FakeLocation: LocationProviding {
    var isAuthorized: Bool
    var fix: LocationCell?
    var names: [LocationCell: String] = [:]
    private(set) var fixCalls = 0
    private(set) var geocoded: [LocationCell] = []

    init(isAuthorized: Bool = true, fix: LocationCell?) {
        self.isAuthorized = isAuthorized
        self.fix = fix
    }

    func currentFix() async -> LocationCell? {
        fixCalls += 1
        return isAuthorized ? fix : nil
    }

    func placeName(for cell: LocationCell) async -> String? {
        geocoded.append(cell)
        return names[cell]
    }
}

/// Spec §3: the location follows the user on every foreground, unless they picked a city.
@MainActor
final class ForegroundLocationTests: XCTestCase {
    private var dir: URL!
    private var store: SnapshotStore!
    private var container: ModelContainer!
    private var source: FakeWeatherSource!
    private var notifier: FakeNotifier!
    private var clock: TestClock!
    private var t0: Date!

    private let austin = LocationCell(latitude: 30.27, longitude: -97.74)
    private let dallas = LocationCell(latitude: 32.78, longitude: -96.80)

    override func setUp() async throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("isobar-foreground-\(UUID().uuidString)")
        store = SnapshotStore(directory: dir)
        container = try SharedModelContainer.make(inMemory: true)
        source = FakeWeatherSource()
        notifier = FakeNotifier()
        t0 = Date(timeIntervalSince1970: 1_799_164_800) // 2027-01-05 16:00 UTC
        clock = TestClock(t0)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private func makeCoordinator() -> RefreshCoordinator {
        let clock = self.clock!
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        return RefreshCoordinator(source: source, store: store, modelContainer: container,
                                  notifier: notifier, now: { clock.now }, calendar: calendar)
    }

    /// Austin stored and fetched 10 minutes ago, so a plain foreground would not fetch.
    private func freshAustin(isManual: Bool) async -> RefreshCoordinator {
        let coordinator = makeCoordinator()
        await coordinator.setLocation(cell: austin, placeName: "Austin, TX", isManual: isManual)
        clock.now = t0.addingTimeInterval(10 * 60)
        XCTAssertEqual(source.bundleCalls, 1)
        return coordinator
    }

    func testAMoveGoesThroughSetLocationAndFetchesForTheNewPlace() async throws {
        let coordinator = await freshAustin(isManual: false)
        let location = FakeLocation(fix: dallas)
        location.names[dallas] = "Dallas, TX"

        await coordinator.foregroundRefresh(location: location)

        XCTAssertEqual(store.location, StoredLocation(cell: dallas, placeName: "Dallas, TX", isManual: false))
        XCTAssertEqual(location.geocoded, [dallas], "only the new cell is named")
        XCTAssertEqual(source.bundleCalls, 2, "a location change fetches even inside the hour")
        let snap = try XCTUnwrap(store.snapshot)
        XCTAssertEqual(snap.cell, dallas)
        XCTAssertEqual(snap.placeName, "Dallas, TX")
        let segments = Set(try container.mainContext.fetch(FetchDescriptor<PressureSample>()).map(\.segment))
        XCTAssertEqual(segments.count, 2, "more than 25 km starts a new segment")
        XCTAssertEqual(coordinator.state, .ready)
    }

    func testAMoveWithoutAPlaceNameStillMoves() async throws {
        let coordinator = await freshAustin(isManual: false)
        await coordinator.foregroundRefresh(location: FakeLocation(fix: dallas))
        XCTAssertEqual(store.location?.cell, dallas)
        XCTAssertEqual(store.location?.placeName, String(localized: "Current Location"))
    }

    func testTheSameCellNeitherNamesNorFetches() async throws {
        let coordinator = await freshAustin(isManual: false)
        let location = FakeLocation(fix: austin)

        await coordinator.foregroundRefresh(location: location)

        XCTAssertEqual(location.fixCalls, 1)
        XCTAssertTrue(location.geocoded.isEmpty, "no geocode for an unchanged cell")
        XCTAssertEqual(store.location, StoredLocation(cell: austin, placeName: "Austin, TX", isManual: false))
        XCTAssertEqual(source.bundleCalls, 1, "the cache is under an hour old")
        XCTAssertEqual(coordinator.state, .ready)

        clock.now = t0.addingTimeInterval(61 * 60)
        await coordinator.foregroundRefresh(location: location)
        XCTAssertEqual(source.bundleCalls, 2, "an ordinary stale foreground still refreshes")
    }

    func testAManualCityIsNeverReplaced() async throws {
        let coordinator = await freshAustin(isManual: true)
        let location = FakeLocation(fix: dallas)

        await coordinator.foregroundRefresh(location: location)

        XCTAssertEqual(location.fixCalls, 0, "no fix is even requested")
        XCTAssertEqual(store.location, StoredLocation(cell: austin, placeName: "Austin, TX", isManual: true))
        XCTAssertEqual(source.bundleCalls, 1)
        XCTAssertEqual(coordinator.state, .ready)
    }

    func testWithoutPermissionTheStoredLocationStays() async throws {
        let coordinator = await freshAustin(isManual: false)
        let location = FakeLocation(isAuthorized: false, fix: dallas)

        await coordinator.foregroundRefresh(location: location)

        XCTAssertEqual(location.fixCalls, 0)
        XCTAssertEqual(store.location?.cell, austin)
        XCTAssertEqual(source.bundleCalls, 1)
        XCTAssertEqual(coordinator.state, .ready)
    }

    func testNoFixInTimeRefreshesTheStoredLocation() async throws {
        let coordinator = await freshAustin(isManual: false)
        clock.now = t0.addingTimeInterval(61 * 60)
        let location = FakeLocation(fix: nil)

        await coordinator.foregroundRefresh(location: location)

        XCTAssertEqual(location.fixCalls, 1)
        XCTAssertEqual(store.location?.cell, austin)
        XCTAssertEqual(source.bundleCalls, 2, "the stale Austin forecast is refreshed")
    }

    func testWithoutAStoredLocationNothingIsAsked() async throws {
        let coordinator = makeCoordinator()
        let location = FakeLocation(fix: dallas)
        await coordinator.foregroundRefresh(location: location)
        XCTAssertEqual(location.fixCalls, 0, "onboarding and the location card own the first fix")
        XCTAssertNil(store.location)
        XCTAssertEqual(coordinator.state, .needsLocation)
    }
}
