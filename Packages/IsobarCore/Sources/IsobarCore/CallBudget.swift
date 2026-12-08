import Foundation

/// Per-device WeatherKit call budget: at most `dailyLimit` calls per local calendar day.
public struct CallBudget: Codable, Equatable, Sendable {
    static let dailyLimit = 12
    static let minForegroundInterval: TimeInterval = 3600

    /// Local calendar date of the recorded calls, formatted "yyyy-MM-dd". Empty before the first call.
    public var day: String
    /// Calls recorded for `day`.
    public var count: Int

    public init(day: String = "", count: Int = 0) {
        self.day = day
        self.count = count
    }

    /// Forward-compatible: missing keys keep their defaults.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        day = try c.decodeIfPresent(String.self, forKey: .day) ?? ""
        count = try c.decodeIfPresent(Int.self, forKey: .count) ?? 0
    }

    public func canCall(now: Date, calendar: Calendar) -> Bool {
        let today = Self.dayString(for: now, calendar: calendar)
        return day != today || count < Self.dailyLimit
    }

    public mutating func record(now: Date, calendar: Calendar) {
        let today = Self.dayString(for: now, calendar: calendar)
        if day != today {
            day = today
            count = 0
        }
        count += 1
    }

    /// True when there is no previous fetch, or the last one is at least `minForegroundInterval` old.
    public static func isStale(lastFetch: Date?, now: Date) -> Bool {
        guard let lastFetch else { return true }
        return now.timeIntervalSince(lastFetch) > minForegroundInterval
    }

    private static func dayString(for date: Date, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}
