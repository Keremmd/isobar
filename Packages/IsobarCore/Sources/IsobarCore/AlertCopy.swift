import Foundation

public enum AlertCopy {
    public static func title(_ level: RiskLevel) -> String {
        switch level {
        case .high: String(localized: "Big pressure drop ahead")
        case .low, .moderate: String(localized: "Pressure drop ahead")
        }
    }

    public static func body(window: RiskWindow, unit: PressureUnit, calendar: Calendar) -> String {
        let drop = unit.formatDelta(window.maxDrop12)
        let end = format(window.lowest ?? window.end, "h a", calendar)
        return String(localized: "Pressure is dropping \(drop) by \(end). Plan ahead.")
    }

    public static func summary(windows: [RiskWindow], unit: PressureUnit, calendar: Calendar) -> String {
        guard let first = windows.min(by: { $0.start < $1.start }),
              let last = windows.max(by: { $0.end < $1.end }) else {
            return String(localized: "Today looks steady. No big pressure drops expected.")
        }
        let startMeridiem = format(first.start, "a", calendar)
        let endMeridiem = format(last.end, "a", calendar)
        let range: String
        if startMeridiem == endMeridiem {
            range = "\(format(first.start, "h", calendar))–\(format(last.end, "h a", calendar))"
        } else {
            range = "\(format(first.start, "h a", calendar))–\(format(last.end, "h a", calendar))"
        }
        return String(localized: "Pressure drop expected \(range) today.")
    }

    private static func format(_ date: Date, _ pattern: String, _ calendar: Calendar) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.dateFormat = pattern
        return f.string(from: date)
    }
}
