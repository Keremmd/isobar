import Foundation
import IsobarCore

/// The 24 hours of pressure before a headache, measured from the stored samples.
enum PressureChange {
    static let window: TimeInterval = 24 * 3600

    /// The largest drop (hPa) within the 24 hours up to the hour of `date`, or nil when no
    /// sample falls in that span. `series` is `PressureHistory.allSegments`, so drops never
    /// run across a location change.
    static func maxDrop(before date: Date, in series: [PressurePoint]) -> Double? {
        let end = Date(timeIntervalSince1970: (date.timeIntervalSince1970 / 3600).rounded(.down) * 3600)
        let start = end.addingTimeInterval(-window)
        let segment = series.filter { $0.date >= start && $0.date <= end }
        guard !segment.isEmpty else { return nil }
        return DropCalculator.drops(windowHours: 24, in: segment).max()
    }
}

/// What free users can see of their log.
enum HistoryLimit {
    static let freeDays = 14

    /// Entries older than this sit behind "Unlock full history"; nil means no limit.
    static func cutoff(now: Date, isPro: Bool) -> Date? {
        isPro ? nil : now.addingTimeInterval(-Double(freeDays) * 86_400)
    }
}

/// History and insights sentences, kept out of the views so they can be tested word for word.
enum HistoryCopy {
    /// The insights card's sentence for the learner's status.
    static func insight(_ result: ThresholdResult, unit: PressureUnit) -> String {
        switch result.status {
        case .found:
            let percent = Int((result.sensitivity * 100).rounded())
            let drop = unit.formatDelta(result.threshold ?? 0)
            return String(localized: "\(percent)% of your headaches started after a drop of \(drop) or more within 12 hours.")
        case .noRelationship:
            return String(localized: "We haven't found a clear link between pressure and your headaches yet.")
        case .insufficientData(let logs, _):
            switch ThresholdLearner.minLogs - logs {
            case ...0: return String(localized: "Still learning from your logs. Keep logging headaches.")
            case 1: return String(localized: "Log 1 more headache to find your personal threshold.")
            case let remaining: return String(localized: "Log \(remaining) more headaches to find your personal threshold.")
            }
        }
    }

    /// "Based on 9 logged headaches", for the insights footnote.
    static func basis(logs: Int) -> String {
        logs == 1 ? String(localized: "Based on 1 logged headache")
                  : String(localized: "Based on \(logs) logged headaches")
    }

    /// The 24 h change before an entry: "Fell 0.21 inHg", "No drop" (also when the drop rounds
    /// to zero in the unit, never "Fell 0.00 inHg"), or "—" without samples.
    static func change(drop: Double?, unit: PressureUnit) -> String {
        guard let drop else { return "—" }
        guard drop > 0.05, (Double(unit.formatValue(drop)) ?? 0) > 0 else { return String(localized: "No drop") }
        return String(localized: "Fell \(unit.formatDelta(drop))")
    }

    static func severityName(_ severity: Int) -> String {
        switch severity {
        case 1: String(localized: "Mild")
        case 3: String(localized: "Severe")
        default: String(localized: "Moderate")
        }
    }

    static let kinds = ["migraine", "sinus", "tension", "other"]

    /// The kind the log sheet starts on: the first of the kinds chosen at onboarding, in the
    /// order they were listed.
    static func defaultKind(from chosen: Set<String>) -> String? {
        kinds.first { chosen.contains($0) }
    }

    static func kindName(_ kind: String) -> String {
        switch kind {
        case "migraine": String(localized: "Migraine")
        case "sinus": String(localized: "Sinus")
        case "tension": String(localized: "Tension")
        default: String(localized: "Other")
        }
    }
}
