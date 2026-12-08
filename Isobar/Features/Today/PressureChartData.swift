import Foundation
import IsobarCore

/// What the Today chart draws, in the display unit. Lines break at gaps longer than
/// `PressureInterpolation.maxGap` and at location changes, and split at now into a past
/// and a forecast stroke that meet on the same point.
struct PressureChartData {
    struct Point: Identifiable, Equatable {
        let date: Date
        let value: Double
        /// One continuous stroke; never joined to another run.
        let run: Int
        let isForecast: Bool
        var id: String { "\(run)-\(date.timeIntervalSince1970)" }
    }

    struct Headache: Identifiable, Equatable {
        let date: Date
        let value: Double
        var id: Date { date }
    }

    static let past: TimeInterval = 24 * 3600
    static let freeAhead: TimeInterval = 24 * 3600
    static let proAhead: TimeInterval = 48 * 3600
    /// Smallest y span, in hPa, so a calm day does not look like a storm.
    static let minimumSpanHPa = 10.0

    let points: [Point]
    let windows: [RiskWindow]
    let headaches: [Headache]
    let now: Date
    let nowValue: Double?
    let xDomain: ClosedRange<Date>
    let yDomain: ClosedRange<Double>
    /// The forecast a free user can't see yet (24–48 h ahead).
    let lockedRange: ClosedRange<Date>?
    let isScrollable: Bool
    let visibleLength: TimeInterval = 72 * 3600
    let initialScroll: Date
    let summary: String
    let unit: PressureUnit

    init(series: [PressurePoint], windows: [RiskWindow], headaches: [Date], now: Date, isPro: Bool,
         unit: PressureUnit, calendar: Calendar) {
        self.now = now
        self.unit = unit
        let dataEnd = now.addingTimeInterval(isPro ? Self.proAhead : Self.freeAhead)
        let domainEnd = now.addingTimeInterval(Self.proAhead)
        var dataStart = now.addingTimeInterval(-Self.past)
        if isPro, let first = series.first?.date { dataStart = min(first, dataStart) }
        xDomain = dataStart...domainEnd
        lockedRange = isPro ? nil : dataEnd...domainEnd
        initialScroll = now.addingTimeInterval(-Self.past)

        let visible = series.filter { $0.date >= dataStart && $0.date <= dataEnd }
        let nowHPa = PressureInterpolation.hPa(at: now, in: series)
        nowValue = nowHPa.map(unit.value(fromHPa:))
        points = Self.strokes(visible, now: now, nowHPa: nowHPa, unit: unit)
        isScrollable = isPro && domainEnd.timeIntervalSince(dataStart) > visibleLength

        self.windows = windows.compactMap { window in
            let start = max(window.start, dataStart), end = min(window.end, dataEnd)
            guard start < end else { return nil }
            var clipped = window
            clipped.start = start
            clipped.end = end
            return clipped
        }

        let values = points.map(\.value)
        yDomain = Self.yDomain(values.isEmpty ? [nowValue ?? unit.value(fromHPa: 1013.25)] : values, unit: unit)
        let floor = yDomain.lowerBound
        self.headaches = headaches
            .filter { $0 >= dataStart && $0 <= min(dataEnd, now) }
            .sorted()
            .map { Headache(date: $0, value: PressureInterpolation.hPa(at: $0, in: series).map(unit.value(fromHPa:)) ?? floor) }

        summary = TodayCopy.chartSummary(series: series, now: now, end: dataEnd, unit: unit, calendar: calendar)
    }

    /// An axis or VoiceOver value in the display unit: coarse for gridlines, unit precision when `precise`.
    func axisLabel(_ value: Double, precise: Bool = false) -> String {
        let digits: Int
        switch unit {
        case .inHg: digits = 2
        case .hPa, .mb: digits = precise ? 1 : 0
        case .mmHg: digits = 0
        }
        return value.formatted(.number.precision(.fractionLength(digits)).grouping(.never)
            .locale(Locale(identifier: "en_US_POSIX")))
    }

    private static func strokes(_ series: [PressurePoint], now: Date, nowHPa: Double?, unit: PressureUnit) -> [Point] {
        var out: [Point] = []
        var run = 0
        var previous: PressurePoint?
        for p in series {
            if let q = previous {
                if q.segment != p.segment || p.date.timeIntervalSince(q.date) > PressureInterpolation.maxGap {
                    run += 1
                } else if q.date <= now, p.date > now {
                    // Same stroke crossing now: end the past at now and start the forecast there.
                    let hPa = q.date == now ? q.hPa : nowHPa
                    if let hPa {
                        let value = unit.value(fromHPa: hPa)
                        if q.date < now { out.append(Point(date: now, value: value, run: run, isForecast: false)) }
                        run += 1
                        out.append(Point(date: now, value: value, run: run, isForecast: true))
                    } else {
                        run += 1
                    }
                }
            }
            out.append(Point(date: p.date, value: unit.value(fromHPa: p.hPa), run: run, isForecast: p.date > now))
            previous = p
        }
        return out
    }

    private static func yDomain(_ values: [Double], unit: PressureUnit) -> ClosedRange<Double> {
        let lo = values.min()!, hi = values.max()!
        let minimum = unit.value(fromHPa: minimumSpanHPa)
        let span = max(hi - lo, minimum) * 1.2
        let mid = (lo + hi) / 2
        return (mid - span / 2)...(mid + span / 2)
    }
}
