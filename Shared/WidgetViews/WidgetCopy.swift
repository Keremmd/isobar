import Foundation
import IsobarCore

/// The widgets' words, kept out of the views so they can be tested word for word.
enum WidgetCopy {
    static var needsLocation: String { String(localized: "Open Isobar to set your location.") }
    static var needsUpdate: String { String(localized: "Open Isobar to update.") }
    static var unlock: String { String(localized: "Unlock with Pro") }
    static var noBigDrops: String { String(localized: "No big drops ahead") }
    static var logHeadache: String { String(localized: "Log headache") }

    /// Widgets show the age only once the cached forecast is more than 12 hours old.
    static let staleAfter: TimeInterval = 12 * 3600

    /// "Updated 13 h ago", or nil while the forecast is 12 hours old or younger.
    static func updatedAgo(fetchedAt: Date, now: Date) -> String? {
        let age = now.timeIntervalSince(fetchedAt)
        guard age > staleAfter else { return nil }
        return String(localized: "Updated \(Int(age / 3600)) h ago")
    }

    /// "↓ Drop Tue 2 PM · Moderate": when the next window starts and its peak level, or
    /// "↓ Drop now · High" for a window already under way at `now` (the entry's hour).
    static func nextDrop(_ window: RiskWindow, now: Date, calendar: Calendar) -> String {
        guard window.start > now else { return String(localized: "↓ Drop now · \(window.peak.title)") }
        let when = ClockFormat.string(window.start, "EEE h a", calendar: calendar)
        return String(localized: "↓ Drop \(when) · \(window.peak.title)")
    }

    /// "Next drop Tuesday 2 PM, High risk.", "Pressure dropping now, High risk." or "No big drops ahead."
    static func spokenNextDrop(_ window: RiskWindow?, now: Date, calendar: Calendar) -> String {
        guard let window else { return "\(noBigDrops)." }
        guard window.start > now else { return String(localized: "Pressure dropping now, \(window.peak.title) risk.") }
        let when = ClockFormat.string(window.start, "EEEE h a", calendar: calendar)
        return String(localized: "Next drop \(when), \(window.peak.title) risk.")
    }

    /// "Pressure 29.84 inches, falling", as Today reads its reading.
    static func spokenPressure(_ forecast: WidgetForecast, unit: PressureUnit) -> String {
        let reading = String(localized: "Pressure \(unit.formatValue(forecast.hPa)) \(unit.spokenName)")
        guard let trend = forecast.trend else { return reading }
        return "\(reading), \(trend.title)"
    }

    /// The risk as Today's badge says it ("Moderate risk from 2 PM."), or the update prompt
    /// once the cached forecast has run out.
    static func spokenRisk(_ forecast: WidgetForecast, calendar: Calendar) -> String {
        guard let headline = forecast.headline else { return needsUpdate }
        return "\(RiskBadge.label(level: headline.level, start: headline.start, calendar: calendar))."
    }

    /// One VoiceOver sentence for a whole widget: pressure, risk and, when stale, the age.
    static func summary(_ forecast: WidgetForecast, unit: PressureUnit, calendar: Calendar) -> String {
        var parts = ["\(spokenPressure(forecast, unit: unit)).", spokenRisk(forecast, calendar: calendar)]
        if let age = forecast.updatedAgo { parts.append("\(age).") }
        return parts.joined(separator: " ")
    }
}
