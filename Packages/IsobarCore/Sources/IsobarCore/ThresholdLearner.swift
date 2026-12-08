import Foundation

public struct ThresholdResult: Equatable, Sendable {
    public enum Status: Equatable, Sendable {
        case insufficientData(logs: Int, days: Int)
        case noRelationship
        case found
    }

    public let status: Status
    /// The personal 12-hour drop threshold in hPa; non-nil only for `.found`.
    public let threshold: Double?
    /// Share of matched headaches preceded by a 12-hour drop >= the candidate.
    public let sensitivity: Double
    /// Share of baseline (headache-free) hours with a 12-hour drop >= the candidate.
    public let falseAlarmRate: Double
    /// Youden's J = sensitivity - falseAlarmRate.
    public let j: Double
    public let matchedLogs: Int

    public init(status: Status, threshold: Double?, sensitivity: Double,
                falseAlarmRate: Double, j: Double, matchedLogs: Int) {
        self.status = status
        self.threshold = threshold
        self.sensitivity = sensitivity
        self.falseAlarmRate = falseAlarmRate
        self.j = j
        self.matchedLogs = matchedLogs
    }
}

public enum ThresholdLearner {
    public static let minLogs = 5
    public static let minDays = 14
    public static let minJ = 0.15
    public static let candidates = stride(from: 1.0, through: 10.0, by: 0.5)

    private static let windowHours = 12
    private static let historyDays = 90.0

    public static func learn(series: [PressurePoint], headaches: [Date], now: Date) -> ThresholdResult {
        // Drops are computed on the full series so points near the 90-day edge keep their trailing window.
        let cutoff = now.addingTimeInterval(-historyDays * 86_400)
        let indices = series.indices.filter { series[$0].date >= cutoff }
        guard let first = indices.first, let last = indices.last else {
            return insufficient(logs: 0, days: 0)
        }
        let drops = DropCalculator.drops(windowHours: windowHours, in: series)

        // Match each headache to the point at its time rounded to the nearest hour.
        var indexByHour: [Int64: Int] = [:]
        for i in indices { indexByHour[Int64(series[i].date.timeIntervalSince1970.rounded())] = i }
        let matched: [Int] = headaches.compactMap { h in
            let rounded = Int64((h.timeIntervalSince1970 / 3600).rounded() * 3600)
            return indexByHour[rounded]
        }

        let spanDays = Int((series[last].date.timeIntervalSince(series[first].date) / 86_400).rounded())
        guard matched.count >= minLogs, spanDays >= minDays else {
            return insufficient(logs: matched.count, days: spanDays)
        }

        // Baseline: points outside [h - 24h, h + 6h] of every headache.
        let baseline = indices.filter { i in
            let t = series[i].date
            return !headaches.contains { h in t >= h.addingTimeInterval(-24 * 3600) && t <= h.addingTimeInterval(6 * 3600) }
        }

        var best: (c: Double, sensitivity: Double, falseAlarm: Double, j: Double)?
        for c in candidates {
            let hits = matched.filter { drops[$0] >= c }.count
            let alarms = baseline.filter { drops[$0] >= c }.count
            let sensitivity = Double(hits) / Double(matched.count)
            let falseAlarm = baseline.isEmpty ? 0 : Double(alarms) / Double(baseline.count)
            let j = sensitivity - falseAlarm
            // Ties go to the highest candidate (fewer alerts).
            if best == nil || j >= best!.j { best = (c, sensitivity, falseAlarm, j) }
        }
        guard let b = best else { return insufficient(logs: matched.count, days: spanDays) }
        let found = b.j >= minJ
        return ThresholdResult(status: found ? .found : .noRelationship,
                               threshold: found ? b.c : nil,
                               sensitivity: b.sensitivity, falseAlarmRate: b.falseAlarm,
                               j: b.j, matchedLogs: matched.count)
    }

    private static func insufficient(logs: Int, days: Int) -> ThresholdResult {
        ThresholdResult(status: .insufficientData(logs: logs, days: days), threshold: nil,
                        sensitivity: 0, falseAlarmRate: 0, j: 0, matchedLogs: logs)
    }
}
