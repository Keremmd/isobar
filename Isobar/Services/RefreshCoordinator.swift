import Foundation
import SwiftData
import WidgetKit
import IsobarCore
import os

/// Fetch → persist → snapshot → plan alerts → reload widgets.
@MainActor @Observable
final class RefreshCoordinator {
    enum State: Equatable {
        case idle, loading, needsLocation, ready, failed(String)
    }

    enum Reason: Sendable {
        case foreground, background, userPull, locationChanged
        /// Re-learn and re-classify from stored samples, never fetching (a headache was added or removed).
        case recompute
    }

    private(set) var state: State = .idle
    /// The last snapshot written, so views observe it instead of polling the store.
    private(set) var snapshot: ForecastSnapshot?
    /// What the learner made of the logged headaches on the last recompute. Set for free and
    /// Pro users alike; only Pro surfaces it (the snapshot's threshold and the insights card).
    private(set) var thresholdResult: ThresholdResult?
    /// Whether iOS lets Isobar notify, as last read (nil until the first read). Settings shows
    /// the alerts switch from it, so the switch never reads on while no alert can arrive.
    private(set) var alertAuthorization: AlertAuthorization?

    @ObservationIgnored private let source: any WeatherSource
    @ObservationIgnored private let store: SnapshotStore
    @ObservationIgnored private let modelContainer: ModelContainer
    @ObservationIgnored private let notifier: any NotificationScheduling
    @ObservationIgnored private let now: () -> Date
    /// The device's calendar and time zone as they are at each use (`autoupdatingCurrent`
    /// in the app), so a process that outlives a time-zone change plans in the new zone.
    @ObservationIgnored private let calendar: Calendar
    @ObservationIgnored private var inFlight: Task<Void, Never>?

    private static let log = Logger(subsystem: "com.isobar.app", category: "refresh")
    private static let pastWindow: TimeInterval = 7 * 86_400
    private static let futureWindow: TimeInterval = 48 * 3600
    private static let learningWindow: TimeInterval = 90 * 86_400 + 12 * 3600
    private static let backfillWindow: TimeInterval = 14 * 86_400
    private static let deliveredRetention: TimeInterval = 3 * 86_400

    init(source: any WeatherSource, store: SnapshotStore, modelContainer: ModelContainer,
         notifier: any NotificationScheduling, now: @escaping () -> Date = Date.init,
         calendar: Calendar = .autoupdatingCurrent) {
        self.source = source
        self.store = store
        self.modelContainer = modelContainer
        self.notifier = notifier
        self.now = now
        self.calendar = calendar
        self.snapshot = store.snapshot
    }

    /// The app's coordinator: WeatherKit (or the mock, see `WeatherSources`), the App Group
    /// store and local notifications.
    static func live(modelContainer: ModelContainer) -> RefreshCoordinator {
        #if DEBUG
        let now: () -> Date = { DebugLaunch.now ?? Date() }
        #else
        let now: () -> Date = Date.init
        #endif
        return RefreshCoordinator(source: WeatherSources.makeDefault(), store: .shared,
                                  modelContainer: modelContainer, notifier: UNNotificationScheduler(), now: now)
    }

    private var history: PressureHistory { PressureHistory(context: modelContainer.mainContext) }

    // MARK: Location

    /// The one entry point for a new location (permission fix, city search, onboarding):
    /// stores it, backfills history when needed, then refreshes for it.
    func setLocation(cell: LocationCell, placeName: String, isManual: Bool) async {
        store.location = StoredLocation(cell: cell, placeName: placeName, isManual: isManual)
        await backfillIfNeeded(cell: cell)
        await refresh(reason: .locationChanged)
    }

    /// The scene became active. A location from a fix (not a city the user picked) follows the
    /// user when permission allows: a new cell goes through `setLocation`, which fetches for it
    /// and starts a segment past 25 km; the same cell is not named again and refreshes as any
    /// foreground does (no fetch while the cache is under an hour old). Without a fix in
    /// `LocationService.fixTimeout`, the stored location refreshes.
    func foregroundRefresh(location: some LocationProviding) async {
        if let stored = store.location, !stored.isManual, location.isAuthorized,
           let cell = await location.currentFix(),
           // Read again: onboarding or Settings may have stored a location during the fix.
           let latest = store.location, !latest.isManual, latest.cell != cell {
            let name = await location.placeName(for: cell) ?? String(localized: "Current Location")
            await setLocation(cell: cell, placeName: name, isManual: false)
        } else {
            await refresh(reason: .foreground)
        }
    }

    // MARK: Refresh

    /// Runs one refresh at a time. A call made while one is running waits for it and returns,
    /// except `.locationChanged`, which then runs its own pass for the new location.
    func refresh(reason: Reason) async {
        await refresh(reason: reason, ownPass: reason == .locationChanged)
    }

    /// `ownPass`: after waiting for a running refresh, run another one instead of returning.
    private func refresh(reason: Reason, ownPass: Bool) async {
        if let running = inFlight {
            await running.value
            guard ownPass else { return }
            while let next = inFlight { await next.value }
        }
        let task = Task {
            await self.run(reason)
            self.inFlight = nil
        }
        inFlight = task
        await task.value
    }

    private func run(_ reason: Reason) async {
        guard let location = store.location else {
            state = .needsLocation
            return
        }
        let now = self.now()
        let previous = store.snapshot
        let lastFetch = previous?.cell == location.cell ? previous?.fetchedAt : nil
        let fresh = reason == .foreground && !CallBudget.isStale(lastFetch: lastFetch, now: now)
            // A recompute reuses the stored samples, unless there is no snapshot to reuse yet.
            || (reason == .recompute && previous != nil)

        var fetched: (current: Double, isSample: Bool)?
        if !fresh && reserveCall(now: now) {
            state = .loading
            do {
                let bundle = try await source.refreshBundle(cell: location.cell, now: now)
                let segment = try history.segment(for: location.cell)
                try history.upsert(bundle.hourly, cell: location.cell, segment: segment, source: "forecast")
                fetched = (bundle.current, source.servesSampleData)
            } catch {
                Self.log.error("Refresh failed: \(error.localizedDescription, privacy: .public)")
                refundCall(reservedAt: now)
                state = .failed(Self.failureMessage(hasLast: previous != nil))
                return
            }
        }

        if reason != .recompute { await backfillLoggedEntries(now: now) }

        do {
            try await recompute(location: location, now: now, previous: previous, fetched: fetched)
        } catch {
            Self.log.error("Recompute failed: \(error.localizedDescription, privacy: .public)")
            state = .failed(Self.failureMessage(hasLast: previous != nil))
        }
    }

    /// Promises the last forecast only when there is one to show.
    private static func failureMessage(hasLast: Bool) -> String {
        hasLast ? String(localized: "Couldn't update the forecast. Showing the last one.")
                : String(localized: "Couldn't get the forecast. Check your connection and try again.")
    }

    private enum RecomputeError: Error { case noData }

    /// Steps 5–9: learn, classify, write the snapshot, plan alerts, reload widgets.
    /// Without a fetch it reuses the stored samples and the previous snapshot's age.
    private func recompute(location: StoredLocation, now: Date, previous: ForecastSnapshot?,
                           fetched: (current: Double, isSample: Bool)?) async throws {
        let history = self.history
        let segment = try history.segment(for: location.cell)
        let series = try history.series(segment: segment, from: now.addingTimeInterval(-Self.pastWindow),
                                        to: now.addingTimeInterval(Self.futureWindow))
        let currentHPa: Double
        let fetchedAt: Date
        let isSample: Bool?
        if let fetched {
            currentHPa = fetched.current
            fetchedAt = now
            isSample = fetched.isSample
        } else if let previous, !series.isEmpty {
            isSample = previous.isSampleData
            currentHPa = previous.cell == location.cell
                ? previous.currentHPa
                : series.last(where: { $0.date <= now })?.hPa ?? previous.currentHPa
            fetchedAt = previous.fetchedAt
        } else {
            throw RecomputeError.noData
        }

        let isPro = store.isPro
        let learning = try history.allSegments(from: now.addingTimeInterval(-Self.learningWindow), to: now)
        let headaches = try modelContainer.mainContext.fetch(FetchDescriptor<HeadacheEntry>()).map(\.date)
        let result = ThresholdLearner.learn(series: learning, headaches: headaches, now: now)
        thresholdResult = result
        let threshold = isPro ? result.threshold : nil

        let classifier = RiskClassifier(personalThreshold: threshold)
        let windows = RiskWindows.find(series: series, levels: classifier.levels(for: series))
        let headline = HeadlineRisk.compute(series: series, classifier: classifier, now: now)
        let snapshot = ForecastSnapshot(
            fetchedAt: fetchedAt, cell: location.cell, placeName: location.placeName, series: series,
            currentHPa: currentHPa, headline: headline, windows: windows, personalThreshold: threshold,
            isSampleData: isSample)
        store.snapshot = snapshot
        self.snapshot = snapshot

        await scheduleAlerts(windows: windows, isPro: isPro, now: now)
        WidgetCenter.shared.reloadAllTimelines()
        state = .ready
    }

    private func scheduleAlerts(windows: [RiskWindow], isPro: Bool, now: Date) async {
        let settings = ProGate.clamp(store.alertSettings, isPro: isPro)
        let unit = store.unit
        let delivered = store.scheduledAlerts.filter { $0.value <= now }
        var planned = AlertPlanner.plan(windows: windows, settings: settings, unit: unit, now: now,
                                        delivered: delivered, calendar: calendar)
        if isPro, let summary = AlertPlanner.morningSummary(windows: windows, settings: settings, unit: unit,
                                                            now: now, calendar: calendar) {
            planned.append(summary)
        }

        await notifier.replaceAll(with: planned)

        let cutoff = now.addingTimeInterval(-Self.deliveredRetention)
        store.update { fields in
            var kept = fields.scheduledAlerts.filter { $0.value <= now && $0.value >= cutoff }
            for alert in planned { kept[alert.id] = alert.fireDate }
            fields.scheduledAlerts = kept
        }
    }

    // MARK: Backfill

    /// First fix: 14 days of hourly history in one call, unless the store already holds
    /// about that much. Callers refresh afterwards.
    func backfillIfNeeded(cell: LocationCell) async {
        let now = self.now()
        do {
            if let oldest = try history.oldestDate(), oldest <= now.addingTimeInterval(-(Self.backfillWindow - 86_400)) {
                return
            }
            guard reserveCall(now: now) else { return }
            let points = try await source.hourlyPressure(cell: cell, from: now.addingTimeInterval(-Self.backfillWindow), to: now)
            let history = self.history
            try history.fillGaps(points.map { ($0.date, $0.hPa) }, cell: cell,
                                 segment: try history.segment(for: cell), source: "history")
        } catch {
            Self.log.error("Backfill failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// One call for the day around a past headache when the 12 hours before it are not
    /// all stored. Uses the location of the nearest stored sample, else the current one.
    /// Returns whether it spent a call. Callers refresh afterwards.
    @discardableResult
    func backfill(for headacheDate: Date) async -> Bool {
        let now = self.now()
        let hour = PressureHistory.hour(headacheDate.addingTimeInterval(1800))
        var spent = false
        do {
            guard hour <= now,
                  try !history.missingHours(from: hour.addingTimeInterval(-12 * 3600), to: hour).isEmpty else { return false }
            let cell: LocationCell
            let segment: Int?
            if let nearest = try history.nearest(to: hour) {
                cell = LocationCell(latitude: nearest.latitude, longitude: nearest.longitude)
                segment = nearest.segment
            } else if let current = store.location?.cell {
                cell = current
                segment = nil
            } else {
                return false
            }
            guard reserveCall(now: now) else { return false }
            spent = true
            let to = min(hour.addingTimeInterval(24 * 3600), now)
            let points = try await source.hourlyPressure(cell: cell, from: hour.addingTimeInterval(-24 * 3600), to: to)
            let history = self.history
            try history.fillGaps(points.map { ($0.date, $0.hPa) }, cell: cell,
                                 segment: try segment ?? history.segment(for: cell), source: "history")
        } catch {
            Self.log.error("Headache backfill failed: \(error.localizedDescription, privacy: .public)")
        }
        return spent
    }

    /// Entries logged outside the app (the widget's button, the Control Center control) are
    /// saved without a backfill. On every refresh except a recompute, backfill the newest entry
    /// of the last 14 days that has no sample within an hour of it in its cell: at most one
    /// call per refresh, always through the budget.
    private func backfillLoggedEntries(now: Date) async {
        let from = now.addingTimeInterval(-Self.backfillWindow)
        let descriptor = FetchDescriptor<HeadacheEntry>(
            predicate: #Predicate { $0.date >= from && $0.date <= now },
            sortBy: [SortDescriptor(\.date, order: .reverse)])
        let calendar = self.calendar
        do {
            let entries = try modelContainer.mainContext.fetch(descriptor).map { ($0.date, $0.cell) }
            let history = self.history
            for (date, entryCell) in entries {
                guard store.budget.canCall(now: now, calendar: calendar) else { return }
                guard let cell = entryCell ?? store.location?.cell,
                      try !history.hasSample(near: date, cell: cell) else { continue }
                if await backfill(for: date) { return }
            }
        } catch {
            Self.log.error("Logged-entry backfill failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: Pro

    /// After the subscription starts or lapses: store the settings clamped to what the user
    /// now has (a lapse drops the Pro lead time and morning summary), then recompute the
    /// threshold, risk and alerts from stored samples.
    func proChanged() async {
        store.update { fields in
            fields.alertSettings = ProGate.clamp(fields.alertSettings, isPro: fields.isPro)
        }
        // Its own pass: a running refresh may already have read the old tier.
        await refresh(reason: .recompute, ownPass: true)
    }

    // MARK: Notifications

    /// Asks for notification permission (onboarding, the Settings toggle) and calls `answered`
    /// as soon as the user answers. On a grant, then plans the alerts again from stored samples:
    /// anything planned before the grant was dropped by the system, so this runs its own pass
    /// even when a refresh (say, onboarding's first location) is already running.
    @discardableResult
    func requestAlertPermission(answered: @MainActor (Bool) -> Void = { _ in }) async -> Bool {
        let granted = await notifier.requestAuthorization()
        alertAuthorization = await notifier.authorization()
        answered(granted)
        if granted { await refresh(reason: .recompute, ownPass: true) }
        return granted
    }

    /// Reads the system setting again (on every foreground and when Settings appears): the
    /// user may have changed it in the Settings app.
    func updateAlertAuthorization() async {
        alertAuthorization = await notifier.authorization()
    }

    // MARK: Headaches

    /// After an entry is saved: fetch the day around it only when no stored sample is within an
    /// hour of it in its cell, then re-learn from stored data. Never fetches a forecast bundle.
    func headacheLogged(at date: Date, cell: LocationCell?) async {
        if let cell = cell ?? store.location?.cell,
           (try? history.hasSample(near: date, cell: cell)) == false {
            await backfill(for: date)
        }
        await refresh(reason: .recompute)
    }

    /// After an entry is deleted: re-learn without it, from stored data.
    func headacheDeleted() async {
        await refresh(reason: .recompute)
    }

    // MARK: Budget

    /// Atomically checks the daily WeatherKit budget and records one call if allowed.
    /// Gives back the call `reserveCall` took for a fetch that failed.
    private func refundCall(reservedAt now: Date) {
        let calendar = self.calendar
        store.update { fields in fields.budget.refund(now: now, calendar: calendar) }
    }

    private func reserveCall(now: Date) -> Bool {
        let calendar = self.calendar
        return store.update { fields in
            guard fields.budget.canCall(now: now, calendar: calendar) else { return false }
            fields.budget.record(now: now, calendar: calendar)
            return true
        }
    }
}
