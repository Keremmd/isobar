import XCTest
import IsobarCore
@testable import Isobar

final class WidgetTimelineTests: XCTestCase {
    private var calendar: Calendar!
    /// Tuesday 2027-01-05 10:00 America/Chicago.
    private var t0: Date!

    override func setUp() {
        calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        calendar.locale = Locale(identifier: "en_US")
        t0 = calendar.date(from: DateComponents(year: 2027, month: 1, day: 5, hour: 10))!
    }

    private func at(_ hours: Double) -> Date { t0.addingTimeInterval(hours * 3600) }

    /// Hourly 1016 hPa from `from` through `to` (hours from t0), with a linear fall of `drop`
    /// over 6 h starting at `dropStart`, then flat.
    private func series(from: Double = -7 * 24, to: Double = 48, dropStart: Double = 2, drop: Double = 4) -> [PressurePoint] {
        stride(from: from, through: to, by: 1).map { h in
            let f = min(max((h - dropStart) / 6, 0), 1)
            return PressurePoint(date: at(h), hPa: 1016 - drop * f, segment: 0)
        }
    }

    private func snapshot(_ series: [PressurePoint], fetchedAt: Date? = nil, threshold: Double? = nil) -> ForecastSnapshot {
        let fetched = fetchedAt ?? t0!
        let classifier = RiskClassifier(personalThreshold: threshold)
        return ForecastSnapshot(
            fetchedAt: fetched, cell: LocationCell(latitude: 30.27, longitude: -97.74), placeName: "Austin, TX",
            series: series, currentHPa: 1016,
            headline: HeadlineRisk.compute(series: series, classifier: classifier, now: fetched),
            windows: RiskWindows.find(series: series, levels: classifier.levels(for: series)),
            personalThreshold: threshold, isSampleData: true)
    }

    private func build(_ snapshot: ForecastSnapshot?, isPro: Bool = true, unit: PressureUnit = .inHg,
                       now: Date) -> WidgetTimeline.Result {
        WidgetTimeline.build(snapshot: snapshot, isPro: isPro, unit: unit, now: now)
    }

    // MARK: Entries

    func testDataEntriesStopTwelveHoursBeforeTheSeriesEndThenRunOut() throws {
        let result = build(snapshot(series(to: 20)), now: at(0.4))
        XCTAssertEqual(result.entries.count, 10, "now … now + 8 h, then the run-out entry")
        XCTAssertEqual(result.entries.first?.date, t0, "starts at the current hour")
        for (a, b) in zip(result.entries, result.entries.dropFirst()) {
            XCTAssertEqual(b.date.timeIntervalSince(a.date), 3600)
        }
        let data = result.entries.dropLast()
        XCTAssertEqual(data.last?.date, at(8), "the last hour with a full 12 h look-ahead")
        XCTAssertTrue(data.allSatisfy { $0.forecast?.headline != nil })

        let runOut = try XCTUnwrap(result.entries.last)
        XCTAssertEqual(runOut.date, at(9))
        XCTAssertNil(runOut.forecast?.headline, "no risk claimed over less than 12 h of data")
        XCTAssertNil(runOut.forecast?.nextWindow)
        XCTAssertEqual(result.reload, .after(at(10)))
    }

    func testASeriesEndingWithinTwelveHoursRunsOutAtOnce() throws {
        // A drop just past the cached series could never show: claim nothing.
        let result = build(snapshot(series(to: 10, dropStart: 11)), now: at(0.4))
        XCTAssertEqual(result.entries.count, 1)
        let entry = try XCTUnwrap(result.entries.first)
        XCTAssertEqual(entry.date, t0)
        let forecast = try XCTUnwrap(entry.forecast)
        XCTAssertNil(forecast.headline)
        XCTAssertNil(forecast.nextWindow)
        XCTAssertEqual(forecast.hPa, 1016, "still the cached pressure for this hour")
        XCTAssertEqual(result.reload, .after(at(1)))
    }

    func testNoEntryWithARiskLooksAheadPastTheSeries() {
        let series = series()
        let end = series.last!.date
        for entry in build(snapshot(series), now: t0).entries where entry.forecast?.headline != nil {
            XCTAssertLessThanOrEqual(entry.date, end.addingTimeInterval(-12 * 3600))
        }
    }

    func testTimelineIsCappedAtFortyEightEntries() {
        let result = build(snapshot(series(to: 72)), now: t0)
        XCTAssertEqual(result.entries.count, 48)
        XCTAssertEqual(result.entries.last?.date, at(47))
        XCTAssertEqual(result.reload, .atEnd, "capped before the run-out hour, so reload at the end")
    }

    func testEachHourRecomputesItsHeadlineAndNextWindow() throws {
        let series = series()
        let snap = snapshot(series)
        let entries = build(snap, now: t0).entries
        let classifier = RiskClassifier(personalThreshold: nil)
        for entry in entries.dropLast() {
            XCTAssertEqual(entry.forecast?.headline,
                           HeadlineRisk.compute(series: series, classifier: classifier, now: entry.date))
        }

        let first = try XCTUnwrap(entries.first?.forecast)
        XCTAssertEqual(first.headline?.level, .moderate)
        let window = try XCTUnwrap(snap.windows.first)
        XCTAssertEqual(first.nextWindow, window)

        let after = try XCTUnwrap(entries.first { $0.date >= window.end }?.forecast)
        XCTAssertEqual(after.headline?.level, .low, "a window that has passed no longer drives a later entry")
        XCTAssertNil(after.nextWindow)
    }

    func testAWindowInProgressIsStillTheNextWindow() throws {
        let snap = snapshot(series())
        let window = try XCTUnwrap(snap.windows.first)
        let entry = try XCTUnwrap(build(snap, now: window.start.addingTimeInterval(3600)).entries.first)
        XCTAssertEqual(entry.forecast?.nextWindow, window)
    }

    func testPersonalThresholdDrivesTheRecomputedHeadline() throws {
        // 4 hPa over 12 h is High against a 3 hPa personal threshold, Moderate generally.
        let entry = try XCTUnwrap(build(snapshot(series(), threshold: 3), now: t0).entries.first)
        XCTAssertEqual(entry.forecast?.headline?.level, .high)
    }

    func testEntryCarriesInterpolatedPressureTrendAndNext24Hours() throws {
        let series = series()
        let entries = build(snapshot(series), now: t0).entries
        let during = try XCTUnwrap(entries.first { $0.date == at(6) }?.forecast)
        XCTAssertEqual(during.hPa, PressureInterpolation.hPa(at: at(6), in: series)!, accuracy: 1e-9)
        XCTAssertEqual(during.trend, .falling)
        XCTAssertEqual(entries.first?.forecast?.trend, .steady)
        XCTAssertEqual(during.chart.first?.date, at(6))
        XCTAssertEqual(during.chart.last?.date, at(30))
        XCTAssertEqual(during.chart.count, 25)
    }

    // MARK: States

    func testNoSnapshotGivesOneNeedsLocationEntry() {
        let now = at(0.4)
        let result = build(nil, isPro: false, now: now)
        XCTAssertEqual(result.entries.count, 1)
        XCTAssertEqual(result.entries.first?.date, now)
        XCTAssertNil(result.entries.first?.forecast)
        XCTAssertEqual(result.entries.first?.isPro, false)
        XCTAssertEqual(result.reload, .never, "the app reloads widgets after it writes a snapshot")
    }

    func testStalenessIsComputedAtEachEntrysDate() {
        let entries = build(snapshot(series(), fetchedAt: at(-11)), now: t0).entries
        XCTAssertNil(entries[0].forecast?.updatedAgo, "11 h old")
        XCTAssertNil(entries[1].forecast?.updatedAgo, "12 h old is not yet stale")
        XCTAssertEqual(entries[2].forecast?.updatedAgo, "Updated 13 h ago")
        XCTAssertEqual(entries[10].forecast?.updatedAgo, "Updated 21 h ago")
    }

    func testFreeStatusAndUnitReachEveryEntry() {
        let entries = build(snapshot(series()), isPro: false, unit: .hPa, now: t0).entries
        XCTAssertFalse(entries.isEmpty)
        XCTAssertTrue(entries.allSatisfy { !$0.isPro && $0.unit == .hPa })
        XCTAssertTrue(build(snapshot(series()), isPro: true, now: t0).entries.allSatisfy(\.isPro))
    }

    func testAForecastThatHasRunOutShowsTheLastValueWithoutARisk() throws {
        let snap = snapshot(series(to: 20), fetchedAt: at(-28))
        let result = build(snap, now: at(30.5))
        XCTAssertEqual(result.entries.count, 1)
        let entry = try XCTUnwrap(result.entries.first)
        XCTAssertEqual(entry.date, at(30))
        let forecast = try XCTUnwrap(entry.forecast)
        XCTAssertNil(forecast.headline, "no forecast covers this hour, so no risk is claimed")
        XCTAssertNil(forecast.nextWindow)
        XCTAssertEqual(forecast.hPa, 1012)
        XCTAssertEqual(forecast.updatedAgo, "Updated 58 h ago")
        XCTAssertEqual(result.reload, .after(at(31)), "keeps the age current until the app refreshes")
    }

    // MARK: Copy

    func testLockRectangularNamesTheNextDropsStartAndPeak() {
        let window = RiskWindow(id: "w", start: at(4), end: at(10), peak: .moderate, maxDrop12: 4)
        XCTAssertEqual(WidgetCopy.nextDrop(window, now: t0, calendar: calendar), "↓ Drop Tue 2 PM · Moderate")
        XCTAssertEqual(WidgetCopy.noBigDrops, "No big drops ahead")
    }

    func testADropAlreadyUnderWayReadsNow() {
        let window = RiskWindow(id: "w", start: at(-3), end: at(5), peak: .high, maxDrop12: 7)
        XCTAssertEqual(WidgetCopy.nextDrop(window, now: t0, calendar: calendar), "↓ Drop now · High")
        XCTAssertEqual(WidgetCopy.spokenNextDrop(window, now: t0, calendar: calendar), "Pressure dropping now, High risk.")
    }

    func testUpdatedAgoOnlyAfterTwelveHours() {
        XCTAssertNil(WidgetCopy.updatedAgo(fetchedAt: t0, now: at(12)))
        XCTAssertEqual(WidgetCopy.updatedAgo(fetchedAt: t0, now: at(12.5)), "Updated 12 h ago")
    }

    func testSpokenSummaryUsesTodaysWording() throws {
        let entries = build(snapshot(series()), now: t0).entries
        let forecast = try XCTUnwrap(entries.first?.forecast)
        let start = try XCTUnwrap(forecast.headline?.start)
        let risk = RiskBadge.label(level: .moderate, start: start, calendar: calendar)
        XCTAssertEqual(risk, "Moderate risk from \(ClockFormat.string(start, "h a", calendar: calendar))")
        XCTAssertEqual(WidgetCopy.summary(forecast, unit: .inHg, calendar: calendar),
                       "Pressure 30.00 inches, steady. \(risk).")

        let falling = try XCTUnwrap(entries.first { $0.date == at(6) }?.forecast)
        XCTAssertTrue(WidgetCopy.summary(falling, unit: .hPa, calendar: calendar)
            .hasPrefix("Pressure 1013.3 hectopascals, falling. "))
    }

    func testSpokenSummaryOfAStaleOrRunOutForecast() throws {
        let stale = try XCTUnwrap(build(snapshot(series(to: 20), fetchedAt: at(-28)), now: at(30)).entries.first?.forecast)
        XCTAssertEqual(WidgetCopy.summary(stale, unit: .inHg, calendar: calendar),
                       "Pressure 29.88 inches. Open Isobar to update. Updated 58 h ago.")
    }

    func testSpokenNextDrop() {
        let window = RiskWindow(id: "w", start: at(4), end: at(10), peak: .high, maxDrop12: 7)
        XCTAssertEqual(WidgetCopy.spokenNextDrop(window, now: t0, calendar: calendar), "Next drop Tuesday 2 PM, High risk.")
        XCTAssertEqual(WidgetCopy.spokenNextDrop(nil, now: t0, calendar: calendar), "No big drops ahead.")
    }
}
