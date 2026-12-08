import Foundation

/// English clock and day text with fixed patterns ("2 PM", "Tue", "Tuesday 8 PM"), so copy
/// reads the same on every device and in tests.
enum ClockFormat {
    static func string(_ date: Date, _ pattern: String, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }
}
