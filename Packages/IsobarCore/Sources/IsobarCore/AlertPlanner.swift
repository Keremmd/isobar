import Foundation

public struct AlertSettings: Codable, Equatable, Sendable {
    public var enabled = true
    public var leadHours = 3
    public var quietStartHour = 22
    public var quietEndHour = 7
    public var minimum: RiskLevel = .high
    public var morningSummaryHour: Int? = nil

    public init() {}

    /// Forward-compatible: missing keys keep their defaults.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? enabled
        leadHours = try c.decodeIfPresent(Int.self, forKey: .leadHours) ?? leadHours
        quietStartHour = try c.decodeIfPresent(Int.self, forKey: .quietStartHour) ?? quietStartHour
        quietEndHour = try c.decodeIfPresent(Int.self, forKey: .quietEndHour) ?? quietEndHour
        minimum = try c.decodeIfPresent(RiskLevel.self, forKey: .minimum) ?? minimum
        morningSummaryHour = try c.decodeIfPresent(Int.self, forKey: .morningSummaryHour) ?? morningSummaryHour
    }
}

public struct PlannedAlert: Equatable, Sendable {
    public var id: String
    public var fireDate: Date
    public var title: String
    public var body: String

    public init(id: String, fireDate: Date, title: String, body: String) {
        self.id = id
        self.fireDate = fireDate
        self.title = title
        self.body = body
    }
}

public enum AlertPlanner {
    public static let maxPerDay = 2
    public static let horizonHours = 48
    private static let windowPrefix = "isobar.window."

    public static func plan(
        windows: [RiskWindow],
        settings: AlertSettings,
        unit: PressureUnit,
        now: Date,
        delivered: [String: Date],
        calendar: Calendar
    ) -> [PlannedAlert] {
        guard settings.enabled else { return [] }
        let horizon = now.addingTimeInterval(Double(horizonHours) * 3600)

        let deliveredStarts = delivered.keys.compactMap(deliveredWindowStart)
        var candidates: [PlannedAlert] = []
        for window in windows.sorted(by: { $0.start < $1.start }) {
            guard window.peak >= settings.minimum,
                  window.start > now, window.start <= horizon,
                  delivered[windowPrefix + window.id] == nil,
                  !deliveredStarts.contains(where: { covers($0, window) }) else { continue }

            var fire = window.start.addingTimeInterval(-Double(settings.leadHours) * 3600)
            if fire < now { fire = now.addingTimeInterval(60) }
            if isQuiet(fire, settings: settings, calendar: calendar) {
                guard let morning = calendar.nextDate(
                    after: fire,
                    matching: DateComponents(hour: settings.quietEndHour, minute: 0, second: 0),
                    matchingPolicy: .nextTime
                ), morning < window.end else { continue }
                fire = morning
            }
            candidates.append(PlannedAlert(
                id: windowPrefix + window.id,
                fireDate: fire,
                title: AlertCopy.title(window.peak),
                body: AlertCopy.body(window: window, unit: unit, calendar: calendar)
            ))
        }

        var perDay: [Date: Int] = [:]
        for (id, fireDate) in delivered where id.hasPrefix(windowPrefix) {
            perDay[calendar.startOfDay(for: fireDate), default: 0] += 1
        }
        var result: [PlannedAlert] = []
        for alert in candidates.sorted(by: { $0.fireDate < $1.fireDate }) {
            let day = calendar.startOfDay(for: alert.fireDate)
            guard perDay[day, default: 0] < maxPerDay else { continue }
            perDay[day, default: 0] += 1
            result.append(alert)
        }
        return result
    }

    /// Forecast revisions move a window's first hour, and so its id. A delivered window alert
    /// covers a candidate whose start is within `coverHours` of the delivered start, or that
    /// contains the delivered start.
    static let coverHours = 3.0

    private static func covers(_ deliveredStart: Date, _ window: RiskWindow) -> Bool {
        abs(deliveredStart.timeIntervalSince(window.start)) <= coverHours * 3600
            || (deliveredStart >= window.start && deliveredStart < window.end)
    }

    /// The start hour of a delivered "isobar.window.<ISO-8601 UTC hour>" id; nil otherwise
    /// (such ids only match exactly).
    private static func deliveredWindowStart(_ id: String) -> Date? {
        guard id.hasPrefix(windowPrefix) else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: String(id.dropFirst(windowPrefix.count)))
    }

    private static func isQuiet(_ date: Date, settings: AlertSettings, calendar: Calendar) -> Bool {
        let hour = calendar.component(.hour, from: date)
        let start = settings.quietStartHour, end = settings.quietEndHour
        if start > end { return hour >= start || hour < end }
        return hour >= start && hour < end
    }

    public static func morningSummary(
        windows: [RiskWindow],
        settings: AlertSettings,
        unit: PressureUnit,
        now: Date,
        calendar: Calendar
    ) -> PlannedAlert? {
        guard let hour = settings.morningSummaryHour,
              let fire = calendar.nextDate(
                after: now,
                matching: DateComponents(hour: hour, minute: 0, second: 0),
                matchingPolicy: .nextTime
              ) else { return nil }

        let dayStart = calendar.startOfDay(for: fire)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86_400)
        let today = windows.filter { $0.start >= dayStart && $0.start < dayEnd }

        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.dateFormat = "yyyy-MM-dd"

        return PlannedAlert(
            id: "isobar.summary." + f.string(from: fire),
            fireDate: fire,
            title: String(localized: "Today's pressure"),
            body: AlertCopy.summary(windows: today, unit: unit, calendar: calendar)
        )
    }
}
