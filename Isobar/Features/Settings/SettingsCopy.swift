import Foundation

enum SettingsCopy {
    /// "10 PM", "12 AM", for an hour of the day 0–23.
    static func hourName(_ hour: Int) -> String {
        let h = ((hour % 24) + 24) % 24
        let twelve = h % 12 == 0 ? 12 : h % 12
        return h < 12 ? String(localized: "\(twelve) AM") : String(localized: "\(twelve) PM")
    }

    /// "1 h", spoken as "1 hour".
    static func leadName(_ hours: Int) -> String { String(localized: "\(hours) h") }
    static func spokenLeadName(_ hours: Int) -> String {
        hours == 1 ? String(localized: "1 hour") : String(localized: "\(hours) hours")
    }

    /// Morning summary times on offer.
    static let summaryHours = Array(5...11)

    /// "Version 1.0 (1)".
    static func version(short: String?, build: String?) -> String {
        switch (short, build) {
        case let (short?, build?): String(localized: "Version \(short) (\(build))")
        case let (short?, nil): String(localized: "Version \(short)")
        default: String(localized: "Version unknown")
        }
    }
}
