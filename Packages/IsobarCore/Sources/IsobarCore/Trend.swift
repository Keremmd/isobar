import Foundation

/// Pressure between stored hours, linear within one segment.
public enum PressureInterpolation {
    /// Neighbouring points further apart than this are a gap, not a line.
    public static let maxGap: TimeInterval = 2 * 3600

    /// The pressure at `date`, or nil outside the series, across a gap or across a location change.
    /// `series` must be sorted by date.
    public static func hPa(at date: Date, in series: [PressurePoint]) -> Double? {
        point(at: date, in: series)?.hPa
    }

    static func point(at date: Date, in series: [PressurePoint]) -> (hPa: Double, segment: Int)? {
        guard let upper = series.firstIndex(where: { $0.date >= date }) else { return nil }
        let b = series[upper]
        if b.date == date { return (b.hPa, b.segment) }
        guard upper > 0 else { return nil }
        let a = series[upper - 1]
        let span = b.date.timeIntervalSince(a.date)
        guard a.segment == b.segment, span <= maxGap else { return nil }
        let f = date.timeIntervalSince(a.date) / span
        return (a.hPa + (b.hPa - a.hPa) * f, a.segment)
    }
}

/// Barometric tendency: the change over the three hours up to now.
public enum PressureTrend: String, Codable, Sendable, CaseIterable {
    case rising, steady, falling

    public static let threshold = 0.5
    public static let window: TimeInterval = 3 * 3600

    public static func classify(change: Double) -> PressureTrend {
        if change >= threshold { return .rising }
        if change <= -threshold { return .falling }
        return .steady
    }

    /// Nil when the series does not cover `now − 3 h … now` within one segment.
    public static func compute(series: [PressurePoint], now: Date) -> PressureTrend? {
        guard let current = PressureInterpolation.point(at: now, in: series),
              let earlier = PressureInterpolation.point(at: now.addingTimeInterval(-window), in: series),
              current.segment == earlier.segment else { return nil }
        return classify(change: current.hPa - earlier.hPa)
    }

    public var title: String {
        switch self {
        case .rising: String(localized: "rising")
        case .steady: String(localized: "steady")
        case .falling: String(localized: "falling")
        }
    }
}
