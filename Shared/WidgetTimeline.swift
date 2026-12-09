import Foundation
import WidgetKit
import IsobarCore

/// One hour of a widget's timeline, built from the cached snapshot alone (widgets never fetch).
struct PressureEntry: TimelineEntry, Equatable, Sendable {
    let date: Date
    let isPro: Bool
    let unit: PressureUnit
    /// Nil until the app has a location and a snapshot.
    let forecast: WidgetForecast?
}

/// What the widgets show for one entry's hour.
struct WidgetForecast: Equatable, Sendable {
    var placeName: String
    /// The pressure at the entry's hour, interpolated from the series.
    var hPa: Double
    var trend: PressureTrend?
    /// The worst risk in the 12 hours from the entry's hour, as on Today. Nil once the cached
    /// series no longer covers those 12 hours, so no risk is claimed without data.
    var headline: Headline?
    /// The earliest risk window still running or ahead at the entry's hour.
    var nextWindow: RiskWindow?
    /// "Updated N h ago" once the forecast is more than 12 hours old at the entry's hour.
    var updatedAgo: String?
    /// The series from the entry's hour through 24 hours later, for the medium chart.
    var chart: [PressurePoint]
}

/// Builds widget timelines from the cached snapshot: hourly entries from the current hour,
/// each with that hour's headline recomputed, for as long as the series covers the headline's
/// full 12-hour look-ahead; then one entry that claims no risk until the app refreshes.
enum WidgetTimeline {
    static let maxEntries = 48
    /// A headline is never computed over less than this much future data.
    static let lookAhead: TimeInterval = 12 * 3600

    enum Reload: Equatable, Sendable {
        case atEnd, never
        case after(Date)
    }

    struct Result: Equatable, Sendable {
        var entries: [PressureEntry]
        var reload: Reload
    }

    static func build(snapshot: ForecastSnapshot?, isPro: Bool, unit: PressureUnit, now: Date) -> Result {
        guard let snapshot, let last = snapshot.series.last else {
            return Result(entries: [PressureEntry(date: now, isPro: isPro, unit: unit, forecast: nil)], reload: .never)
        }
        let first = hour(now)
        let lastCovered = last.date.addingTimeInterval(-lookAhead)
        let classifier = RiskClassifier(personalThreshold: snapshot.personalThreshold)
        let dates = first <= lastCovered
            ? stride(from: first.timeIntervalSince1970, through: lastCovered.timeIntervalSince1970, by: 3600)
                .prefix(maxEntries)
                .map { Date(timeIntervalSince1970: $0) }
            : []
        var entries = dates.map { date in
            PressureEntry(date: date, isPro: isPro, unit: unit,
                          forecast: forecast(snapshot, classifier: classifier, at: date))
        }
        if let lastDate = dates.last, lastDate < lastCovered {
            return Result(entries: entries, reload: .atEnd)       // capped before the look-ahead runs short
        }
        // The look-ahead runs short from here: the cached value and its age, no risk, hourly
        // until the app refreshes.
        let runOut = dates.last.map { $0.addingTimeInterval(3600) } ?? first
        entries.append(PressureEntry(date: runOut, isPro: isPro, unit: unit,
                                     forecast: runOutForecast(snapshot, at: runOut)))
        return Result(entries: entries, reload: .after(runOut.addingTimeInterval(3600)))
    }

    private static func forecast(_ snapshot: ForecastSnapshot, classifier: RiskClassifier, at date: Date) -> WidgetForecast {
        let series = snapshot.series
        let chartEnd = date.addingTimeInterval(24 * 3600)
        return WidgetForecast(
            placeName: snapshot.placeName,
            hPa: PressureInterpolation.hPa(at: date, in: series) ?? snapshot.currentHPa,
            trend: PressureTrend.compute(series: series, now: date),
            headline: HeadlineRisk.compute(series: series, classifier: classifier, now: date),
            nextWindow: snapshot.windows.filter { $0.end > date }.min { $0.start < $1.start },
            updatedAgo: WidgetCopy.updatedAgo(fetchedAt: snapshot.fetchedAt, now: date),
            chart: series.filter { $0.date >= date && $0.date <= chartEnd })
    }

    /// The cached pressure for `date` (the last value once past the series), with no headline,
    /// window or chart.
    private static func runOutForecast(_ snapshot: ForecastSnapshot, at date: Date) -> WidgetForecast {
        let series = snapshot.series
        return WidgetForecast(
            placeName: snapshot.placeName,
            hPa: PressureInterpolation.hPa(at: date, in: series) ?? series.last?.hPa ?? snapshot.currentHPa,
            trend: PressureTrend.compute(series: series, now: date),
            headline: nil, nextWindow: nil,
            updatedAgo: WidgetCopy.updatedAgo(fetchedAt: snapshot.fetchedAt, now: date),
            chart: [])
    }

    private static func hour(_ date: Date) -> Date {
        Date(timeIntervalSince1970: (date.timeIntervalSince1970 / 3600).rounded(.down) * 3600)
    }
}
