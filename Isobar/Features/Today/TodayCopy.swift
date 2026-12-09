import Foundation
import IsobarCore

/// The sentences on Today, kept out of the views so they can be tested word for word.
enum TodayCopy {
    /// Below this change over the chart's forecast, the chart summary calls pressure steady.
    private static let summaryChange = 1.0

    /// "Drop of 0.21 inHg expected · Tue 2 PM–8 PM": from the window's start to where the drop
    /// bottoms out (the window's end for windows without `lowest`), or "Steady for the next 12 hours".
    static func detail(headline: Headline, windows: [RiskWindow], unit: PressureUnit, calendar: Calendar) -> String {
        guard headline.level != .low, let start = headline.start else {
            return String(localized: "Steady for the next 12 hours")
        }
        let drop = unit.formatDelta(headline.drop12)
        let window = windows.first { $0.start <= start && start < $0.end }
            ?? windows.filter { $0.end > start }.min { $0.start < $1.start }
        guard let window else {
            let from = ClockFormat.string(start, "EEE h a", calendar: calendar)
            return String(localized: "Drop of \(drop) expected from \(from)")
        }
        let bottom = window.lowest.flatMap { $0 > window.start ? $0 : nil } ?? window.end
        let range = timeRange(window.start, bottom, calendar: calendar)
        return String(localized: "Drop of \(drop) expected · \(range)")
    }

    /// "Tue 2 PM–8 PM", or "Tue 4 PM–Wed 12 AM" across midnight.
    static func timeRange(_ start: Date, _ end: Date, calendar: Calendar) -> String {
        let from = ClockFormat.string(start, "EEE h a", calendar: calendar)
        let lastHour = end.addingTimeInterval(-1)
        let to = calendar.isDate(start, inSameDayAs: lastHour) && calendar.isDate(start, inSameDayAs: end)
            ? ClockFormat.string(end, "h a", calendar: calendar)
            : ClockFormat.string(end, "EEE h a", calendar: calendar)
        return "\(from)–\(to)"
    }

    /// The chart in one sentence for VoiceOver:
    /// "Pressure falls from 30.05 to 29.84 inches by Tuesday 8 PM".
    static func chartSummary(series: [PressurePoint], now: Date, end: Date, unit: PressureUnit,
                             calendar: Calendar) -> String {
        let ahead = series.filter { $0.date > now && $0.date <= end }
        guard let first = ahead.first,
              let low = ahead.min(by: { $0.hPa < $1.hPa }),
              let high = ahead.max(by: { $0.hPa < $1.hPa }),
              let last = ahead.last else {
            return String(localized: "No pressure forecast yet")
        }
        let start = PressureInterpolation.hPa(at: now, in: series) ?? first.hPa
        let from = unit.formatValue(start)
        let name = spokenName(unit)
        let fall = start - low.hPa
        let rise = high.hPa - start
        if fall >= rise, fall >= summaryChange {
            let when = ClockFormat.string(low.date, "EEEE h a", calendar: calendar)
            return String(localized: "Pressure falls from \(from) to \(unit.formatValue(low.hPa)) \(name) by \(when)")
        }
        if rise >= summaryChange {
            let when = ClockFormat.string(high.date, "EEEE h a", calendar: calendar)
            return String(localized: "Pressure rises from \(from) to \(unit.formatValue(high.hPa)) \(name) by \(when)")
        }
        let through = ClockFormat.string(last.date, "EEEE h a", calendar: calendar)
        return String(localized: "Pressure holds near \(from) \(name) through \(through)")
    }

    /// The Threshold row's note for Pro users who have no threshold yet.
    static func thresholdLearning(logged: Int) -> String {
        switch ThresholdLearner.minLogs - logged {
        case ...0: String(localized: "Still learning from your logs. Keep logging headaches.")
        case 1: String(localized: "Log 1 more headache and Isobar learns the drop that matters to you")
        case let remaining: String(localized: "Log \(remaining) more headaches and Isobar learns the drop that matters to you")
        }
    }

    /// "Updated 3 h ago" once the forecast is more than 2 hours old.
    static func updatedAgo(fetchedAt: Date, now: Date) -> String? {
        let age = now.timeIntervalSince(fetchedAt)
        guard age > 2 * 3600 else { return nil }
        return String(localized: "Updated \(Int(age / 3600)) h ago")
    }

    /// The unit as VoiceOver should say it.
    static func spokenName(_ unit: PressureUnit) -> String {
        switch unit {
        case .inHg: String(localized: "inches")
        case .hPa: String(localized: "hectopascals")
        case .mb: String(localized: "millibars")
        case .mmHg: String(localized: "millimeters of mercury")
        }
    }
}
