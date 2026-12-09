import Foundation

public enum RiskLevel: Int, Comparable, Codable, Sendable {
    case low, moderate, high

    public static func < (lhs: RiskLevel, rhs: RiskLevel) -> Bool { lhs.rawValue < rhs.rawValue }

    public var title: String {
        switch self {
        case .low: String(localized: "Low")
        case .moderate: String(localized: "Moderate")
        case .high: String(localized: "High")
        }
    }
}

public struct RiskClassifier: Sendable {
    public let personalThreshold: Double?

    public init(personalThreshold: Double?) {
        self.personalThreshold = personalThreshold
    }

    public func level(drop6: Double, drop12: Double, drop24: Double) -> RiskLevel {
        if let t = personalThreshold {
            if drop12 >= t { return .high }
            if drop12 >= 0.6 * t { return .moderate }
            return .low
        }
        if drop12 >= 6 || drop24 >= 8 { return .high }
        if drop12 >= 3 || drop6 >= 2.5 { return .moderate }
        return .low
    }

    public func levels(for series: [PressurePoint]) -> [RiskLevel] {
        let d6 = DropCalculator.drops(windowHours: 6, in: series)
        let d12 = DropCalculator.drops(windowHours: 12, in: series)
        let d24 = DropCalculator.drops(windowHours: 24, in: series)
        return series.indices.map { level(drop6: d6[$0], drop12: d12[$0], drop24: d24[$0]) }
    }
}

public struct RiskWindow: Codable, Equatable, Sendable {
    public var id: String
    public var start: Date
    public var end: Date
    public var peak: RiskLevel
    public var maxDrop12: Double
    /// The hour with the lowest pressure inside the window: where the drop bottoms out.
    /// Nil for windows stored before this field existed.
    public var lowest: Date?

    public init(id: String, start: Date, end: Date, peak: RiskLevel, maxDrop12: Double, lowest: Date? = nil) {
        self.id = id
        self.start = start
        self.end = end
        self.peak = peak
        self.maxDrop12 = maxDrop12
        self.lowest = lowest
    }

    private enum CodingKeys: String, CodingKey {
        case id, start, end, peak, maxDrop12, lowest
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        start = try c.decode(Date.self, forKey: .start)
        end = try c.decode(Date.self, forKey: .end)
        peak = try c.decode(RiskLevel.self, forKey: .peak)
        maxDrop12 = try c.decode(Double.self, forKey: .maxDrop12)
        lowest = try c.decodeIfPresent(Date.self, forKey: .lowest)
    }
}

public enum RiskWindows {
    /// Largest timestamp distance between two qualifying points that still merges them
    /// (a gap of at most 2 non-qualifying hours).
    private static let mergeInterval: TimeInterval = 3 * 3600

    public static func find(series: [PressurePoint], levels: [RiskLevel], minimum: RiskLevel = .moderate) -> [RiskWindow] {
        precondition(series.count == levels.count, "series and levels must be the same length")
        let qualifying = series.indices.filter { levels[$0] >= minimum }
        guard !qualifying.isEmpty else { return [] }
        let drop12 = DropCalculator.drops(windowHours: 12, in: series)

        var groups: [[Int]] = [[qualifying[0]]]
        for i in qualifying.dropFirst() {
            let previous = groups[groups.count - 1].last!
            if series[i].date.timeIntervalSince(series[previous].date) <= mergeInterval {
                groups[groups.count - 1].append(i)
            } else {
                groups.append([i])
            }
        }

        return groups.map { group in
            let start = series[group.first!].date
            let end = series[group.last!].date.addingTimeInterval(3600)
            let span = group.first!...group.last!
            // `min(by:)` keeps the first of tied minimums, so the earliest bottom hour wins.
            let lowest = span.min { series[$0].hPa < series[$1].hPa }.map { series[$0].date }
            return RiskWindow(
                id: windowID(for: start),
                start: start,
                end: end,
                peak: group.map { levels[$0] }.max() ?? minimum,
                maxDrop12: span.map { drop12[$0] }.max() ?? 0,
                lowest: lowest
            )
        }
    }

    /// ISO-8601 UTC, truncated to the hour, e.g. "2027-01-05T14:00:00Z". Locale and time zone independent.
    static func windowID(for date: Date) -> String {
        let hour = (date.timeIntervalSince1970 / 3600).rounded(.down)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let c = calendar.dateComponents([.year, .month, .day, .hour], from: Date(timeIntervalSince1970: hour * 3600))
        return String(format: "%04d-%02d-%02dT%02d:00:00Z", c.year!, c.month!, c.day!, c.hour!)
    }
}

public struct Headline: Codable, Equatable, Sendable {
    public var level: RiskLevel
    public var start: Date?
    public var drop12: Double

    public init(level: RiskLevel, start: Date?, drop12: Double) {
        self.level = level
        self.start = start
        self.drop12 = drop12
    }
}

public enum HeadlineRisk {
    public static func compute(series: [PressurePoint], classifier: RiskClassifier, now: Date) -> Headline {
        let end = now.addingTimeInterval(12 * 3600)
        let levels = classifier.levels(for: series)
        let drop12 = DropCalculator.drops(windowHours: 12, in: series)
        let span = series.indices.filter { series[$0].date >= now && series[$0].date < end }
        guard let worst = span.map({ levels[$0] }).max() else {
            return Headline(level: .low, start: nil, drop12: 0)
        }
        let start = worst == .low ? nil : span.first { levels[$0] == worst }.map { series[$0].date }
        return Headline(level: worst, start: start, drop12: span.map { drop12[$0] }.max() ?? 0)
    }
}
