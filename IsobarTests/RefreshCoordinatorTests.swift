import XCTest
import SwiftData
import WeatherKit
import IsobarCore
@testable import Isobar

// MARK: - Fakes

final class Locked<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Value
    init(_ value: Value) { self.value = value }
    func withLock<R>(_ body: (inout Value) -> R) -> R {
        lock.lock(); defer { lock.unlock() }
        return body(&value)
    }
    var current: Value { withLock { $0 } }
}

final class FakeWeatherSource: WeatherSource {
    struct State {
        var pressure: @Sendable (Date) -> Double = { _ in 1016 }
        var error: (any Error)?
        var delay: Duration = .zero
        var bundleCalls = 0
        var hourlyCalls: [(from: Date, to: Date)] = []
    }
    let state = Locked(State())

    var bundleCalls: Int { state.current.bundleCalls }
    var hourlyCalls: [(from: Date, to: Date)] { state.current.hourlyCalls }
    func set(_ body: (inout State) -> Void) { state.withLock(body) }

    private static func hours(from: Date, to: Date) -> [Date] {
        let start = (from.timeIntervalSince1970 / 3600).rounded(.up) * 3600
        return stride(from: start, through: to.timeIntervalSince1970, by: 3600).map { Date(timeIntervalSince1970: $0) }
    }

    func refreshBundle(cell: LocationCell, now: Date) async throws -> (current: Double, hourly: [(Date, Double)]) {
        let s = state.withLock { s -> State in s.bundleCalls += 1; return s }
        if s.delay > .zero { try await Task.sleep(for: s.delay) }
        if let error = s.error { throw error }
        let hourly = Self.hours(from: now.addingTimeInterval(-24 * 3600), to: now.addingTimeInterval(48 * 3600))
        return (s.pressure(now), hourly.map { ($0, s.pressure($0)) })
    }

    func hourlyPressure(cell: LocationCell, from: Date, to: Date) async throws -> [(date: Date, hPa: Double)] {
        let s = state.withLock { s -> State in s.hourlyCalls.append((from, to)); return s }
        if let error = s.error { throw error }
        return Self.hours(from: from, to: to).map { (date: $0, hPa: s.pressure($0)) }
    }

    func currentPressure(cell: LocationCell) async throws -> Double {
        if let error = state.current.error { throw error }
        return 1016
    }
}

final class FakeNotifier: NotificationScheduling {
    let calls = Locked<[[PlannedAlert]]>([])
    /// "replace" and "authorize" in the order they happened.
    let events = Locked<[String]>([])
    /// What iOS would say about notifications; a request answers it.
    let status: Locked<AlertAuthorization>
    private let grants: Bool
    private let replaceDelay: Duration
    init(grants: Bool = true, status: AlertAuthorization = .notDetermined, replaceDelay: Duration = .zero) {
        self.grants = grants
        self.status = Locked(status)
        self.replaceDelay = replaceDelay
    }
    func replaceAll(with alerts: [PlannedAlert]) async {
        if replaceDelay > .zero { try? await Task.sleep(for: replaceDelay) }
        calls.withLock { $0.append(alerts) }
        events.withLock { $0.append("replace") }
    }
    func requestAuthorization() async -> Bool {
        events.withLock { $0.append("authorize") }
        status.withLock { $0 = grants ? .allowed : .denied }
        return grants
    }
    func authorization() async -> AlertAuthorization { status.current }
}

final class TestClock: @unchecked Sendable {
    private let box: Locked<Date>
    init(_ date: Date) { box = Locked(date) }
    var now: Date {
        get { box.current }
        set { box.withLock { $0 = newValue } }
    }
}

// MARK: - Tests

@MainActor
final class RefreshCoordinatorTests: XCTestCase {
    private var dir: URL!
    private var store: SnapshotStore!
    private var container: ModelContainer!
    private var source: FakeWeatherSource!
    private var notifier: FakeNotifier!
    private var clock: TestClock!
    private var calendar: Calendar!
    /// 2027-01-05 10:00 America/Chicago.
    private var t0: Date!

    private let austin = LocationCell(latitude: 30.27, longitude: -97.74)
    private let dallas = LocationCell(latitude: 32.78, longitude: -96.80)
    private let austinNorth = LocationCell(latitude: 30.31, longitude: -97.72)

    override func setUp() async throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("isobar-refresh-\(UUID().uuidString)")
        store = SnapshotStore(directory: dir)
        container = try SharedModelContainer.make(inMemory: true)
        source = FakeWeatherSource()
        notifier = FakeNotifier()
        calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        t0 = calendar.date(from: DateComponents(year: 2027, month: 1, day: 5, hour: 10))!
        clock = TestClock(t0)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private func makeCoordinator() -> RefreshCoordinator {
        let clock = self.clock!
        return RefreshCoordinator(source: source, store: store, modelContainer: container,
                                  notifier: notifier, now: { clock.now }, calendar: calendar)
    }

    /// Flat 1016 hPa, then a linear drop of `amount` over 10 h starting tomorrow 12:00 local (t0 + 26 h).
    private func useDrop(_ amount: Double, shiftHours: Double = 0) {
        let start = t0.addingTimeInterval((26 + shiftHours) * 3600)
        source.set { $0.pressure = { t in
            let h = t.timeIntervalSince(start) / 3600
            return 1016 - amount * min(max(h, 0), 10) / 10
        } }
    }

    private func allSamples() throws -> [PressureSample] {
        try container.mainContext.fetch(FetchDescriptor<PressureSample>(sortBy: [SortDescriptor(\.date)]))
    }

    private func assertHourlyContiguous(_ series: [PressurePoint], file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertFalse(series.isEmpty, file: file, line: line)
        for (a, b) in zip(series, series.dropFirst()) {
            XCTAssertEqual(b.date.timeIntervalSince(a.date), 3600, "one sample per hour, strictly increasing", file: file, line: line)
            XCTAssertEqual(a.segment, b.segment, file: file, line: line)
        }
        for p in series {
            XCTAssertEqual(p.date.timeIntervalSince1970.truncatingRemainder(dividingBy: 3600), 0, file: file, line: line)
        }
    }

    private func setLocation(_ cell: LocationCell, _ name: String) {
        store.location = StoredLocation(cell: cell, placeName: name, isManual: true)
    }

    // MARK: Review focus

    func testNoLocationProducesNeedsLocationState() async {
        let coordinator = makeCoordinator()
        await coordinator.refresh(reason: .foreground)
        XCTAssertEqual(coordinator.state, .needsLocation)
        XCTAssertEqual(source.bundleCalls, 0)
        XCTAssertTrue(notifier.calls.current.isEmpty)
        XCTAssertNil(store.snapshot)
    }

    func testRefreshWritesSnapshotAndSchedulesHighAlertForFreeUser() async throws {
        setLocation(austin, "Austin, TX")
        useDrop(7)
        let coordinator = makeCoordinator()
        await coordinator.refresh(reason: .userPull)

        XCTAssertEqual(coordinator.state, .ready)
        let snap = try XCTUnwrap(store.snapshot)
        XCTAssertEqual(snap.fetchedAt, t0)
        XCTAssertEqual(snap.cell, austin)
        XCTAssertEqual(snap.placeName, "Austin, TX")
        XCTAssertEqual(snap.currentHPa, 1016)
        XCTAssertNil(snap.personalThreshold)
        XCTAssertTrue(snap.windows.contains { $0.peak == .high })
        assertHourlyContiguous(snap.series)
        XCTAssertGreaterThanOrEqual(snap.series.first!.date, t0.addingTimeInterval(-7 * 86_400))
        XCTAssertLessThanOrEqual(snap.series.last!.date, t0.addingTimeInterval(48 * 3600))

        let calls = notifier.calls.current
        XCTAssertEqual(calls.count, 1)
        XCTAssertEqual(calls[0].count, 1)
        let alert = try XCTUnwrap(calls[0].first)
        XCTAssertTrue(alert.id.hasPrefix("isobar.window."))
        XCTAssertGreaterThan(alert.fireDate, t0)
        XCTAssertEqual(store.scheduledAlerts, [alert.id: alert.fireDate])
        XCTAssertEqual(store.budget.count, 1)
        XCTAssertEqual(source.bundleCalls, 1)
    }

    func testRefreshPublishesTheLearnersResultForFreeUsersToo() async throws {
        setLocation(austin, "Austin, TX")
        useDrop(7)
        let coordinator = makeCoordinator()
        XCTAssertNil(coordinator.thresholdResult)
        await coordinator.refresh(reason: .userPull)

        let result = try XCTUnwrap(coordinator.thresholdResult)
        guard case .insufficientData(let logs, _) = result.status else { return XCTFail("\(result.status)") }
        XCTAssertEqual(logs, 0)
        XCTAssertNil(store.snapshot?.personalThreshold, "free users still get no personal threshold")
    }

    // MARK: Logging spends no forecast calls

    func testHeadacheLoggedWithSamplesAlreadyStoredMakesNoCalls() async throws {
        setLocation(austin, "Austin, TX")
        let coordinator = makeCoordinator()
        await coordinator.refresh(reason: .userPull)       // stores now - 24 h ... now + 48 h
        let budget = store.budget.count
        clock.now = t0.addingTimeInterval(3600)
        await coordinator.headacheLogged(at: t0.addingTimeInterval(-3 * 3600), cell: austin)
        XCTAssertEqual(source.bundleCalls, 1, "no forecast fetch")
        XCTAssertEqual(source.hourlyCalls.count, 0, "no backfill: samples exist near the entry")
        XCTAssertEqual(store.budget.count, budget)
    }

    func testHeadacheLoggedWithoutSamplesBackfillsOnceAndNeverFetchesAForecast() async throws {
        setLocation(austin, "Austin, TX")
        let coordinator = makeCoordinator()
        await coordinator.refresh(reason: .userPull)
        let budget = store.budget.count
        clock.now = t0.addingTimeInterval(3600)
        await coordinator.headacheLogged(at: t0.addingTimeInterval(-3 * 86_400), cell: austin)
        XCTAssertEqual(source.hourlyCalls.count, 1, "the day around a past headache was backfilled")
        XCTAssertEqual(source.bundleCalls, 1, "no forecast fetch")
        XCTAssertEqual(store.budget.count, budget + 1, "exactly one call spent")
        XCTAssertNotNil(coordinator.thresholdResult)
    }

    func testHeadacheDeletedRecomputesWithoutAnyCall() async throws {
        setLocation(austin, "Austin, TX")
        let coordinator = makeCoordinator()
        await coordinator.refresh(reason: .userPull)
        let budget = store.budget.count
        let fetchedAt = try XCTUnwrap(coordinator.snapshot).fetchedAt
        clock.now = t0.addingTimeInterval(3600)
        await coordinator.headacheDeleted()
        XCTAssertEqual(source.bundleCalls, 1)
        XCTAssertEqual(source.hourlyCalls.count, 0)
        XCTAssertEqual(store.budget.count, budget)
        XCTAssertEqual(coordinator.state, .ready)
        XCTAssertEqual(coordinator.snapshot?.fetchedAt, fetchedAt, "the forecast keeps its age")
    }

    // MARK: Entries logged outside the app (widget, control)

    private func insertHeadache(_ date: Date, cell: LocationCell? = nil) throws {
        container.mainContext.insert(HeadacheEntry(date: date, severity: 2, cell: cell ?? austin))
        try container.mainContext.save()
    }

    func testForegroundBackfillsAnEntryLoggedOutsideTheApp() async throws {
        setLocation(austin, "Austin, TX")
        let coordinator = makeCoordinator()
        await coordinator.refresh(reason: .userPull)       // stores now - 24 h ... now + 48 h
        let entry = t0.addingTimeInterval(-3 * 86_400)
        try insertHeadache(entry)
        let budget = store.budget.count

        clock.now = t0.addingTimeInterval(1800)
        await coordinator.refresh(reason: .foreground)
        XCTAssertEqual(source.bundleCalls, 1, "the forecast is fresh, no bundle fetch")
        XCTAssertEqual(source.hourlyCalls.count, 1, "the day around the entry was backfilled")
        XCTAssertEqual(store.budget.count, budget + 1, "through the call budget")
        XCTAssertTrue(try allSamples().contains { abs($0.date.timeIntervalSince(entry)) < 3600 })

        clock.now = t0.addingTimeInterval(2400)
        await coordinator.refresh(reason: .foreground)
        XCTAssertEqual(source.hourlyCalls.count, 1, "already sampled, nothing more to fetch")
    }

    func testAtMostOneBackfillPerRefresh() async throws {
        setLocation(austin, "Austin, TX")
        let coordinator = makeCoordinator()
        await coordinator.refresh(reason: .userPull)
        try insertHeadache(t0.addingTimeInterval(-3 * 86_400))
        try insertHeadache(t0.addingTimeInterval(-9 * 86_400))

        clock.now = t0.addingTimeInterval(1800)
        await coordinator.refresh(reason: .foreground)
        XCTAssertEqual(source.hourlyCalls.count, 1)
        clock.now = t0.addingTimeInterval(2 * 3600)
        await coordinator.refresh(reason: .background)
        XCTAssertEqual(source.bundleCalls, 2, "a background refresh fetches")
        XCTAssertEqual(source.hourlyCalls.count, 2, "the second entry on the next refresh")
        clock.now = t0.addingTimeInterval(2.5 * 3600)
        await coordinator.refresh(reason: .foreground)
        XCTAssertEqual(source.hourlyCalls.count, 2, "both entries are sampled now")
    }

    func testBackfillOfLoggedEntriesSkipsSampledOldAndRecomputeRefreshes() async throws {
        setLocation(austin, "Austin, TX")
        let coordinator = makeCoordinator()
        await coordinator.refresh(reason: .userPull)
        try insertHeadache(t0.addingTimeInterval(-3 * 3600))          // inside the fetched day
        try insertHeadache(t0.addingTimeInterval(-15 * 86_400))       // older than 14 days
        try insertHeadache(t0.addingTimeInterval(-4 * 86_400))        // unsampled

        clock.now = t0.addingTimeInterval(1800)
        await coordinator.refresh(reason: .recompute)
        XCTAssertEqual(source.hourlyCalls.count, 0, "a recompute never spends a call")

        await coordinator.refresh(reason: .foreground)
        XCTAssertEqual(source.hourlyCalls.count, 1)
        let call = try XCTUnwrap(source.hourlyCalls.first)
        let entry = t0.addingTimeInterval(-4 * 86_400)
        XCTAssertTrue(call.from < entry && entry < call.to, "fetched the day around the unsampled entry")
    }

    func testBackfillOfLoggedEntriesRespectsTheBudget() async throws {
        setLocation(austin, "Austin, TX")
        let coordinator = makeCoordinator()
        await coordinator.refresh(reason: .userPull)
        try insertHeadache(t0.addingTimeInterval(-3 * 86_400))
        store.update { fields in
            while fields.budget.canCall(now: self.t0, calendar: self.calendar) {
                fields.budget.record(now: self.t0, calendar: self.calendar)
            }
        }
        clock.now = t0.addingTimeInterval(1800)
        await coordinator.refresh(reason: .foreground)
        XCTAssertEqual(source.hourlyCalls.count, 0)
    }

    func testProGetsModerateAlertsAndSummary() async throws {
        setLocation(austin, "Austin, TX")
        useDrop(4)
        store.isPro = true
        var settings = AlertSettings()
        settings.morningSummaryHour = 8
        store.alertSettings = settings
        let coordinator = makeCoordinator()
        await coordinator.refresh(reason: .userPull)

        let snap = try XCTUnwrap(store.snapshot)
        XCTAssertFalse(snap.windows.isEmpty)
        XCTAssertTrue(snap.windows.allSatisfy { $0.peak == .moderate })
        let alerts = try XCTUnwrap(notifier.calls.current.last)
        XCTAssertEqual(alerts.filter { $0.id.hasPrefix("isobar.window.") }.count, 1)
        XCTAssertEqual(alerts.filter { $0.id.hasPrefix("isobar.summary.") }.count, 1)
        XCTAssertEqual(Set(store.scheduledAlerts.keys), Set(alerts.map(\.id)))
    }

    func testFreeUserGetsNoModerateAlertOrSummary() async throws {
        setLocation(austin, "Austin, TX")
        useDrop(4)
        var settings = AlertSettings()
        settings.morningSummaryHour = 8
        store.alertSettings = settings
        let coordinator = makeCoordinator()
        await coordinator.refresh(reason: .userPull)

        XCTAssertFalse(try XCTUnwrap(store.snapshot).windows.isEmpty)
        XCTAssertEqual(notifier.calls.current, [[]])
        XCTAssertTrue(store.scheduledAlerts.isEmpty)
    }

    func testFetchFailureKeepsSnapshotAndNotifications() async throws {
        setLocation(austin, "Austin, TX")
        let previous = ForecastSnapshot(
            fetchedAt: t0.addingTimeInterval(-3 * 3600), cell: austin, placeName: "Austin, TX",
            series: [PressurePoint(date: t0.addingTimeInterval(-3 * 3600), hPa: 1012, segment: 0)],
            currentHPa: 1012, headline: Headline(level: .low, start: nil, drop12: 0),
            windows: [], personalThreshold: nil)
        store.snapshot = previous
        let fire = t0.addingTimeInterval(5 * 3600)
        store.scheduledAlerts = ["isobar.window.2027-01-05T21:00:00Z": fire]
        source.set { $0.error = URLError(.notConnectedToInternet) }

        let coordinator = makeCoordinator()
        await coordinator.refresh(reason: .userPull)

        XCTAssertTrue(notifier.calls.current.isEmpty)
        XCTAssertEqual(store.snapshot, previous)
        XCTAssertEqual(store.scheduledAlerts, ["isobar.window.2027-01-05T21:00:00Z": fire])
        XCTAssertEqual(coordinator.state, .failed("Couldn't update the forecast. Showing the last one."))
    }

    /// With nothing to fall back on, the message doesn't promise a last forecast.
    func testFirstFetchFailureDoesNotPromiseALastForecast() async {
        setLocation(austin, "Austin, TX")
        source.set { $0.error = URLError(.notConnectedToInternet) }

        let coordinator = makeCoordinator()
        await coordinator.refresh(reason: .userPull)

        XCTAssertNil(store.snapshot)
        XCTAssertEqual(coordinator.state, .failed("Couldn't get the forecast. Check your connection and try again."))
    }

    /// A failed fetch gives its call back, so tapping Try again while offline can't use up the day.
    func testFailedFetchDoesNotSpendTheCallBudget() async {
        setLocation(austin, "Austin, TX")
        source.set { $0.error = URLError(.notConnectedToInternet) }
        let coordinator = makeCoordinator()
        for _ in 0..<15 {  // more than the 12 calls a day
            await coordinator.refresh(reason: .userPull)
        }
        XCTAssertEqual(store.budget.count, 0)
        XCTAssertEqual(source.bundleCalls, 15)

        source.set { $0.error = nil }
        await coordinator.refresh(reason: .userPull)
        XCTAssertNotNil(store.snapshot)
        XCTAssertEqual(store.budget.count, 1)
    }

    // MARK: Budget and staleness

    func testForegroundWithinHourDoesNotFetch() async {
        setLocation(austin, "Austin, TX")
        let coordinator = makeCoordinator()
        await coordinator.refresh(reason: .userPull)
        XCTAssertEqual(source.bundleCalls, 1)

        clock.now = t0.addingTimeInterval(30 * 60)
        await coordinator.refresh(reason: .foreground)
        XCTAssertEqual(source.bundleCalls, 1)
        XCTAssertEqual(coordinator.state, .ready)
        XCTAssertEqual(store.snapshot?.fetchedAt, t0)

        clock.now = t0.addingTimeInterval(61 * 60)
        await coordinator.refresh(reason: .foreground)
        XCTAssertEqual(source.bundleCalls, 2)
    }

    func testBudgetExhaustedSkipsFetch() async {
        setLocation(austin, "Austin, TX")
        let coordinator = makeCoordinator()
        await coordinator.refresh(reason: .userPull)
        XCTAssertEqual(source.bundleCalls, 1)

        clock.now = t0.addingTimeInterval(2 * 3600)
        var exhausted = CallBudget()
        for _ in 0..<12 { exhausted.record(now: clock.now, calendar: calendar) }
        store.budget = exhausted

        await coordinator.refresh(reason: .userPull)
        XCTAssertEqual(source.bundleCalls, 1)
        XCTAssertEqual(store.budget, exhausted)
        XCTAssertEqual(coordinator.state, .ready)
        XCTAssertEqual(store.snapshot?.fetchedAt, t0, "recompute keeps the age of the data")
        XCTAssertEqual(notifier.calls.current.count, 2, "recompute still replans alerts")
    }

    func testConcurrentRefreshesShareOneFetch() async {
        setLocation(austin, "Austin, TX")
        source.set { $0.delay = .milliseconds(100) }
        let coordinator = makeCoordinator()
        async let first: Void = coordinator.refresh(reason: .foreground)
        async let second: Void = coordinator.refresh(reason: .userPull)
        _ = await (first, second)
        XCTAssertEqual(source.bundleCalls, 1)
        XCTAssertEqual(store.budget.count, 1)
        XCTAssertEqual(notifier.calls.current.count, 1)
    }

    // MARK: Segments

    func testLocationJumpStartsNewSegment() async throws {
        setLocation(austin, "Austin, TX")
        let coordinator = makeCoordinator()
        await coordinator.refresh(reason: .userPull)

        setLocation(dallas, "Dallas, TX")
        clock.now = t0.addingTimeInterval(2 * 3600)
        await coordinator.refresh(reason: .locationChanged)

        XCTAssertEqual(Set(try allSamples().map(\.segment)), [0, 1])
        let snap = try XCTUnwrap(store.snapshot)
        XCTAssertEqual(snap.cell, dallas)
        assertHourlyContiguous(snap.series)
        XCTAssertTrue(snap.series.allSatisfy { $0.segment == 1 })
    }

    func testReturningToEarlierCityStartsNewSegment() async throws {
        let coordinator = makeCoordinator()
        setLocation(austin, "Austin, TX")
        await coordinator.refresh(reason: .userPull)
        setLocation(dallas, "Dallas, TX")
        clock.now = t0.addingTimeInterval(2 * 3600)
        await coordinator.refresh(reason: .locationChanged)
        setLocation(austin, "Austin, TX")
        clock.now = t0.addingTimeInterval(4 * 3600)
        await coordinator.refresh(reason: .locationChanged)

        XCTAssertEqual(Set(try allSamples().map(\.segment)), [0, 1, 2])
        let snap = try XCTUnwrap(store.snapshot)
        assertHourlyContiguous(snap.series)
        XCTAssertTrue(snap.series.allSatisfy { $0.segment == 2 })
        XCTAssertEqual(snap.series.count, 73, "now − 24 h … now + 48 h of the new segment only")
    }

    func testSmallMoveKeepsSegmentAndOneSamplePerHour() async throws {
        setLocation(austin, "Austin, TX")
        let coordinator = makeCoordinator()
        await coordinator.refresh(reason: .userPull)
        setLocation(austinNorth, "Austin, TX")
        clock.now = t0.addingTimeInterval(3 * 3600)
        await coordinator.refresh(reason: .locationChanged)

        let samples = try allSamples()
        XCTAssertEqual(Set(samples.map(\.segment)), [0])
        let hours = samples.map { Int($0.date.timeIntervalSince1970 / 3600) }
        XCTAssertEqual(hours.count, Set(hours).count, "no two samples share an hour within a segment")
        let snap = try XCTUnwrap(store.snapshot)
        assertHourlyContiguous(snap.series)
        XCTAssertEqual(snap.series.first?.date, t0.addingTimeInterval(-24 * 3600))
        XCTAssertEqual(snap.series.last?.date, t0.addingTimeInterval(51 * 3600))
    }

    func testNewerFetchOverwritesSameCellAndHour() async throws {
        setLocation(austin, "Austin, TX")
        let coordinator = makeCoordinator()
        await coordinator.refresh(reason: .userPull)
        source.set { $0.pressure = { _ in 1009 } }
        clock.now = t0.addingTimeInterval(2 * 3600)
        await coordinator.refresh(reason: .userPull)

        let samples = try allSamples()
        let atT0 = samples.filter { $0.date == t0 }
        XCTAssertEqual(atT0.count, 1)
        XCTAssertEqual(atT0.first?.hPa, 1009)
    }

    // MARK: Alert bookkeeping

    func testDeliveredAlertIsKeptAndNotRescheduled() async throws {
        setLocation(austin, "Austin, TX")
        useDrop(7)
        let coordinator = makeCoordinator()
        await coordinator.refresh(reason: .userPull)
        let alert = try XCTUnwrap(notifier.calls.current.last?.first)

        clock.now = alert.fireDate.addingTimeInterval(3600)
        await coordinator.refresh(reason: .userPull)
        let second = try XCTUnwrap(notifier.calls.current.last)
        XCTAssertFalse(second.contains { $0.id == alert.id }, "a delivered window is never scheduled again")
        XCTAssertEqual(store.scheduledAlerts[alert.id], alert.fireDate)

        clock.now = alert.fireDate.addingTimeInterval(4 * 86_400)
        await coordinator.refresh(reason: .userPull)
        XCTAssertNil(store.scheduledAlerts[alert.id], "delivered entries older than 3 days are pruned")
    }

    func testShiftedDropAfterDeliveryDoesNotRealert() async throws {
        setLocation(austin, "Austin, TX")
        useDrop(7)
        let coordinator = makeCoordinator()
        await coordinator.refresh(reason: .userPull)
        let alert = try XCTUnwrap(notifier.calls.current.last?.first)
        XCTAssertTrue(alert.id.hasPrefix("isobar.window."))

        clock.now = alert.fireDate.addingTimeInterval(3600)
        useDrop(7, shiftHours: 1)
        await coordinator.refresh(reason: .userPull)

        let window = try XCTUnwrap(store.snapshot?.windows.first { $0.end > clock.now })
        XCTAssertNotEqual("isobar.window." + window.id, alert.id, "the forecast moved the window's start hour")
        let second = try XCTUnwrap(notifier.calls.current.last)
        XCTAssertFalse(second.contains { $0.id.hasPrefix("isobar.window.") }, "the delivered alert covers the shifted window")
    }

    func testPendingAlertIsNotTreatedAsDelivered() async throws {
        setLocation(austin, "Austin, TX")
        useDrop(7)
        let coordinator = makeCoordinator()
        await coordinator.refresh(reason: .userPull)
        let alert = try XCTUnwrap(notifier.calls.current.last?.first)

        clock.now = t0.addingTimeInterval(2 * 3600)
        await coordinator.refresh(reason: .userPull)
        XCTAssertEqual(notifier.calls.current.last?.map(\.id), [alert.id], "a pending alert is planned again, not lost")
    }

    // MARK: Backfill and learning

    func testBackfillIfNeededFetchesFourteenDaysOnce() async throws {
        setLocation(austin, "Austin, TX")
        let coordinator = makeCoordinator()
        await coordinator.refresh(reason: .userPull)
        await coordinator.backfillIfNeeded(cell: austin)

        XCTAssertEqual(source.hourlyCalls.count, 1)
        XCTAssertEqual(source.hourlyCalls.first?.from, t0.addingTimeInterval(-14 * 86_400))
        XCTAssertEqual(source.hourlyCalls.first?.to, t0)
        let samples = try allSamples()
        XCTAssertEqual(samples.first?.date, t0.addingTimeInterval(-14 * 86_400))
        XCTAssertEqual(Set(samples.map(\.segment)), [0])
        XCTAssertEqual(store.budget.count, 2)

        await coordinator.backfillIfNeeded(cell: austin)
        XCTAssertEqual(source.hourlyCalls.count, 1)
    }

    func testBackfillForHeadacheDateFetchesOnlyWhenMissing() async throws {
        setLocation(austin, "Austin, TX")
        let coordinator = makeCoordinator()
        await coordinator.refresh(reason: .userPull)
        await coordinator.backfillIfNeeded(cell: austin)
        XCTAssertEqual(source.hourlyCalls.count, 1)

        await coordinator.backfill(for: t0.addingTimeInterval(-3 * 86_400))
        XCTAssertEqual(source.hourlyCalls.count, 1, "samples already cover that date")

        let old = t0.addingTimeInterval(-20 * 86_400)
        await coordinator.backfill(for: old)
        XCTAssertEqual(source.hourlyCalls.count, 2)
        let samples = try allSamples()
        XCTAssertTrue(samples.contains { abs($0.date.timeIntervalSince(old)) < 3600 })
    }

    func testProSnapshotUsesLearnedThreshold() async throws {
        // A 6 hPa fall over 6 h every 72 h, bottoming out at t0 − 12 h + k·72 h; a headache at each bottom.
        let bottom = t0.addingTimeInterval(-12 * 3600)
        source.set { $0.pressure = { t in
            let period = 72.0
            var s = (t.timeIntervalSince(bottom) / 3600).truncatingRemainder(dividingBy: period)
            if s < 0 { s += period }
            return s < 66 ? 1010 + 6 * s / 66 : 1016 - (s - 66)
        } }
        let context = container.mainContext
        for k in 0..<5 {
            context.insert(HeadacheEntry(date: bottom.addingTimeInterval(-Double(k) * 72 * 3600), severity: 2, cell: austin))
        }
        try context.save()
        setLocation(austin, "Austin, TX")
        store.isPro = true

        let coordinator = makeCoordinator()
        await coordinator.refresh(reason: .userPull)
        await coordinator.backfillIfNeeded(cell: austin)
        clock.now = t0.addingTimeInterval(2 * 3600)
        await coordinator.refresh(reason: .userPull)
        XCTAssertEqual(store.snapshot?.personalThreshold, 6.0)

        store.isPro = false
        await coordinator.refresh(reason: .userPull)
        XCTAssertNil(store.snapshot?.personalThreshold, "free users get the general thresholds")
    }

    func testSetLocationBackfillsOnceThenRefreshes() async throws {
        let coordinator = makeCoordinator()
        await coordinator.setLocation(cell: austin, placeName: "Austin, TX", isManual: false)

        XCTAssertEqual(store.location, StoredLocation(cell: austin, placeName: "Austin, TX", isManual: false))
        XCTAssertEqual(source.hourlyCalls.count, 1, "14-day backfill")
        XCTAssertEqual(source.bundleCalls, 1)
        XCTAssertEqual(coordinator.state, .ready)
        let snap = try XCTUnwrap(store.snapshot)
        XCTAssertEqual(snap.placeName, "Austin, TX")
        XCTAssertEqual(coordinator.snapshot, snap, "the coordinator publishes what it stored")
        XCTAssertEqual(snap.series.first?.date, t0.addingTimeInterval(-7 * 86_400), "backfilled history reaches 7 days back")

        await coordinator.setLocation(cell: austinNorth, placeName: "Austin, TX", isManual: true)
        XCTAssertEqual(source.hourlyCalls.count, 1, "history is already there, no second backfill")
        XCTAssertEqual(source.bundleCalls, 2, "a location change always refreshes")
        XCTAssertEqual(store.location?.isManual, true)
    }

    func testCoordinatorStartsWithStoredSnapshot() async throws {
        setLocation(austin, "Austin, TX")
        await makeCoordinator().refresh(reason: .userPull)
        let stored = try XCTUnwrap(store.snapshot)
        XCTAssertEqual(makeCoordinator().snapshot, stored)
    }

    func testSnapshotRecordsSampleData() async throws {
        setLocation(austin, "Austin, TX")
        await makeCoordinator().refresh(reason: .userPull)
        XCTAssertEqual(store.snapshot?.isSampleData, false)

        let mock = RefreshCoordinator(source: MockWeatherSource(calendar: calendar), store: store,
                                      modelContainer: container, notifier: notifier,
                                      now: { [clock] in clock!.now }, calendar: calendar)
        clock.now = t0.addingTimeInterval(2 * 3600)
        await mock.refresh(reason: .userPull)
        XCTAssertEqual(store.snapshot?.isSampleData, true)

        clock.now = t0.addingTimeInterval(2 * 3600 + 600)
        await mock.refresh(reason: .foreground)
        XCTAssertEqual(store.snapshot?.isSampleData, true, "a recompute without a fetch keeps the provenance")
    }

    // MARK: Weather sources

    private func headline(_ mock: MockWeatherSource, at now: Date) async throws -> (Headline, [RiskWindow]) {
        let bundle = try await mock.refreshBundle(cell: austin, now: now)
        let series = bundle.hourly.map { PressurePoint(date: $0.0, hPa: $0.1, segment: 0) }
        let classifier = RiskClassifier(personalThreshold: nil)
        return (HeadlineRisk.compute(series: series, classifier: classifier, now: now),
                RiskWindows.find(series: series, levels: classifier.levels(for: series)))
    }

    func testMockScenariosGiveTheirHeadlineAtAnyHour() async throws {
        for hour in 0..<24 {
            let now = t0.addingTimeInterval(Double(hour) * 3600 + 1234)
            let calm = try await headline(MockWeatherSource(scenario: .calm, calendar: calendar), at: now)
            XCTAssertEqual(calm.0.level, .low, "calm at +\(hour) h")
            XCTAssertTrue(calm.1.isEmpty, "calm has no risk window at +\(hour) h")

            let moderate = try await headline(MockWeatherSource(scenario: .moderate, calendar: calendar), at: now)
            XCTAssertEqual(moderate.0.level, .moderate, "moderate at +\(hour) h")
            XCTAssertTrue(moderate.1.allSatisfy { $0.peak == .moderate }, "moderate peaks at +\(hour) h")
            XCTAssertFalse(moderate.1.isEmpty)

            let high = try await headline(MockWeatherSource(scenario: .high, calendar: calendar), at: now)
            XCTAssertEqual(high.0.level, .high, "high at +\(hour) h")
            let start = try XCTUnwrap(high.0.start)
            XCTAssertGreaterThan(start, now, "the drop is still ahead at +\(hour) h")
        }
    }

    func testMockScenarioLaunchArguments() {
        let calm = WeatherSources.makeDefault(arguments: ["Isobar", "-mockWeather", "-mockScenario", "calm"])
        XCTAssertEqual((calm as? MockWeatherSource)?.scenario, .calm)
        let moderate = WeatherSources.makeDefault(arguments: ["Isobar", "-mockWeather", "-mockScenario", "moderate"])
        XCTAssertEqual((moderate as? MockWeatherSource)?.scenario, .moderate)
        let fallback = WeatherSources.makeDefault(arguments: ["Isobar", "-mockWeather"])
        XCTAssertEqual((fallback as? MockWeatherSource)?.scenario, .tomorrowNoon, "without a scenario the mock keeps its default drop")
        let ignored = WeatherSources.makeDefault(arguments: ["Isobar", "-mockScenario", "calm"])
        XCTAssertNil(ignored as? MockWeatherSource, "-mockScenario alone does not switch to the mock")
    }

    func testSourcesReportSampleData() async throws {
        XCTAssertTrue(MockWeatherSource().servesSampleData)
        XCTAssertFalse(FakeWeatherSource().servesSampleData)

        let primary = FakeWeatherSource()
        primary.set { $0.error = WeatherError.permissionDenied }
        let fallback = FallbackWeatherSource(primary: primary, fallback: MockWeatherSource(calendar: calendar))
        XCTAssertFalse(fallback.servesSampleData)
        _ = try await fallback.refreshBundle(cell: austin, now: t0)
        XCTAssertTrue(fallback.servesSampleData)
        primary.set { $0.error = nil }
        _ = try await fallback.refreshBundle(cell: austin, now: t0)
        XCTAssertFalse(fallback.servesSampleData)
    }


    func testMockWeatherHasOneHighWindowTomorrowAfternoon() async throws {
        let mock = MockWeatherSource(calendar: calendar)
        let bundle = try await mock.refreshBundle(cell: austin, now: t0)
        let series = bundle.hourly.map { PressurePoint(date: $0.0, hPa: $0.1, segment: 0) }
        let classifier = RiskClassifier(personalThreshold: nil)
        let windows = RiskWindows.find(series: series, levels: classifier.levels(for: series))
        XCTAssertEqual(windows.count, 1)
        let window = try XCTUnwrap(windows.first)
        XCTAssertEqual(window.peak, .high)
        let noon = t0.addingTimeInterval(26 * 3600)
        XCTAssertGreaterThanOrEqual(window.start, noon)
        XCTAssertLessThanOrEqual(window.start, noon.addingTimeInterval(10 * 3600))
        XCTAssertEqual(bundle.hourly.first?.0, t0.addingTimeInterval(-24 * 3600))
        XCTAssertEqual(bundle.hourly.last?.0, t0.addingTimeInterval(48 * 3600))
    }

    func testFailingMockThrows() async {
        do {
            _ = try await MockWeatherSource(failing: true, calendar: calendar).refreshBundle(cell: austin, now: t0)
            XCTFail("expected an error")
        } catch {}
    }

    func testFallbackUsesMockOnAuthorizationError() async throws {
        let primary = FakeWeatherSource()
        primary.set { $0.error = NSError(domain: "WeatherDaemon.WDSJWTAuthenticatorServiceListener.Errors", code: 2) }
        let fallback = FallbackWeatherSource(primary: primary, fallback: MockWeatherSource(calendar: calendar))
        let bundle = try await fallback.refreshBundle(cell: austin, now: t0)
        XCTAssertEqual(bundle.hourly.count, 73)

        primary.set { $0.error = WeatherError.permissionDenied }
        _ = try await fallback.refreshBundle(cell: austin, now: t0)
    }

    func testFallbackRethrowsOtherErrors() async {
        let primary = FakeWeatherSource()
        primary.set { $0.error = URLError(.notConnectedToInternet) }
        let fallback = FallbackWeatherSource(primary: primary, fallback: MockWeatherSource(calendar: calendar))
        do {
            _ = try await fallback.refreshBundle(cell: austin, now: t0)
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual((error as? URLError)?.code, .notConnectedToInternet)
        }
    }
}

// MARK: - Pro changes

@MainActor
final class ProChangeTests: XCTestCase {
    private var dir: URL!
    private var store: SnapshotStore!
    private var container: ModelContainer!
    private var source: FakeWeatherSource!
    private var notifier: FakeNotifier!

    override func setUp() async throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("isobar-pro-\(UUID().uuidString)")
        store = SnapshotStore(directory: dir)
        container = try SharedModelContainer.make(inMemory: true)
        source = FakeWeatherSource()
        notifier = FakeNotifier()
        store.location = StoredLocation(cell: LocationCell(latitude: 30.27, longitude: -97.74),
                                        placeName: "Austin, TX", isManual: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: dir)
    }

    func testLapseClampsStoredSettingsAndRecomputesWithoutFetching() async throws {
        let coordinator = RefreshCoordinator(source: source, store: store, modelContainer: container, notifier: notifier)
        store.isPro = true
        await coordinator.refresh(reason: .userPull)
        XCTAssertEqual(source.bundleCalls, 1)
        var settings = AlertSettings()
        settings.leadHours = 6
        settings.morningSummaryHour = 8
        settings.quietStartHour = 21
        store.alertSettings = settings

        store.isPro = false
        await coordinator.proChanged()

        XCTAssertEqual(store.alertSettings.leadHours, 3)
        XCTAssertNil(store.alertSettings.morningSummaryHour)
        XCTAssertEqual(store.alertSettings.quietStartHour, 21)
        XCTAssertEqual(source.bundleCalls, 1, "a Pro change recomputes from stored samples")
        XCTAssertEqual(notifier.calls.current.count, 2, "and replans the alerts")
    }

    func testSubscribingKeepsTheStoredChoices() async throws {
        let coordinator = RefreshCoordinator(source: source, store: store, modelContainer: container, notifier: notifier)
        var settings = AlertSettings()
        settings.quietEndHour = 8
        store.alertSettings = settings
        store.isPro = true
        await coordinator.proChanged()
        XCTAssertEqual(store.alertSettings.leadHours, 3)
        XCTAssertEqual(store.alertSettings.quietEndHour, 8)
    }

    /// Onboarding: the user subscribes while the first refresh is already past its Pro check
    /// (here, waiting on the notification center). The purchase still gets a Pro pass of its own.
    func testSubscribingDuringARunningRefreshReplansAfterIt() async throws {
        let start = Date().addingTimeInterval(26 * 3600)
        source.set { $0.pressure = { t in 1016 - 4 * min(max(t.timeIntervalSince(start) / 3600, 0), 10) / 10 } }
        let notifier = FakeNotifier(replaceDelay: .milliseconds(300))
        let coordinator = RefreshCoordinator(source: source, store: store, modelContainer: container, notifier: notifier)
        let first = Task { await coordinator.refresh(reason: .userPull) }
        try await Task.sleep(for: .milliseconds(100))
        store.isPro = true
        await coordinator.proChanged()
        await first.value

        let calls = notifier.calls.current
        XCTAssertEqual(calls.count, 2, "the running pass's free plan, then a Pro plan")
        XCTAssertEqual(calls.first?.count, 0, "free users get no Moderate alert")
        XCTAssertEqual(calls.last?.filter { $0.id.hasPrefix("isobar.window.") }.count, 1, "Pro gets the Moderate alert")
        XCTAssertEqual(source.bundleCalls, 1, "the Pro pass recomputes from stored samples")
    }
}

// MARK: - Notification permission

@MainActor
final class AlertPermissionTests: XCTestCase {
    private var dir: URL!
    private var store: SnapshotStore!
    private var container: ModelContainer!
    private var source: FakeWeatherSource!

    override func setUp() async throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("isobar-permission-\(UUID().uuidString)")
        store = SnapshotStore(directory: dir)
        container = try SharedModelContainer.make(inMemory: true)
        source = FakeWeatherSource()
        store.location = StoredLocation(cell: LocationCell(latitude: 30.27, longitude: -97.74),
                                        placeName: "Austin, TX", isManual: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: dir)
    }

    func testAGrantReplansTheAlertsWithoutFetching() async throws {
        let notifier = FakeNotifier(grants: true)
        let coordinator = RefreshCoordinator(source: source, store: store, modelContainer: container, notifier: notifier)
        await coordinator.refresh(reason: .userPull)
        var answer: Bool?
        let granted = await coordinator.requestAlertPermission { answer = $0 }
        XCTAssertTrue(granted)
        XCTAssertEqual(answer, true)
        XCTAssertEqual(notifier.events.current, ["replace", "authorize", "replace"], "the grant is followed by a replan")
        XCTAssertEqual(source.bundleCalls, 1, "from stored samples")
    }

    func testADenialDoesNotReplan() async throws {
        let notifier = FakeNotifier(grants: false)
        let coordinator = RefreshCoordinator(source: source, store: store, modelContainer: container, notifier: notifier)
        await coordinator.refresh(reason: .userPull)
        var answer: Bool?
        let granted = await coordinator.requestAlertPermission { answer = $0 }
        XCTAssertFalse(granted)
        XCTAssertEqual(answer, false)
        XCTAssertEqual(notifier.events.current, ["replace", "authorize"])
    }

    /// Onboarding: the first location's refresh is still running when alerts are allowed.
    /// Its plan may predate the grant, so the grant still gets a pass of its own.
    func testAGrantDuringARunningRefreshStillReplansAfterIt() async throws {
        let notifier = FakeNotifier(grants: true)
        let coordinator = RefreshCoordinator(source: source, store: store, modelContainer: container, notifier: notifier)
        source.set { $0.delay = .milliseconds(300) }
        let first = Task { await coordinator.refresh(reason: .locationChanged) }
        try await Task.sleep(for: .milliseconds(50))
        await coordinator.requestAlertPermission()
        await first.value
        XCTAssertEqual(notifier.events.current, ["authorize", "replace", "replace"],
                       "the running refresh's plan, then one made after the grant")
        XCTAssertEqual(source.bundleCalls, 1)
    }
}
