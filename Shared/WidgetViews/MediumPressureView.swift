import SwiftUI
import WidgetKit
import Charts
import IsobarCore

/// The Pro home-screen widget: the reading and risk, the next 24 hours, the next drop and a
/// button that logs a headache without opening the app.
struct MediumPressureView: View {
    let entry: PressureEntry
    @Environment(\.calendar) private var calendar

    var body: some View {
        if !entry.isPro {
            // The real layout (or a sample one) behind the lock; no Log button while locked.
            MediumForecastLayout(entry: entry.forecast == nil ? .sample(date: entry.date, isPro: false) : entry,
                                 showsLogButton: false)
                .proLocked(true)
        } else if entry.forecast != nil {
            MediumForecastLayout(entry: entry, showsLogButton: true)
        } else {
            WidgetMessage(text: WidgetCopy.needsLocation, symbol: "location")
        }
    }
}

private struct MediumForecastLayout: View {
    let entry: PressureEntry
    let showsLogButton: Bool
    @Environment(\.calendar) private var calendar

    var body: some View {
        if let forecast = entry.forecast {
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 0) {
                    reading(forecast)
                    Spacer(minLength: 6)
                    if showsLogButton { logButton }
                }
                .frame(width: 128, alignment: .leading)
                ahead(forecast)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private func reading(_ forecast: WidgetForecast) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(entry.unit.formatValue(forecast.hPa))
                .font(Theme.reading(size: 36))
                .tracking(-0.9)
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            WidgetUnitLine(forecast: forecast, unit: entry.unit)
            WidgetRiskLabel(forecast: forecast)
                .padding(.top, 8)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(summary(forecast))
    }

    private func summary(_ forecast: WidgetForecast) -> String {
        guard forecast.headline != nil else { return WidgetCopy.summary(forecast, unit: entry.unit, calendar: calendar) }
        return WidgetCopy.summary(forecast, unit: entry.unit, calendar: calendar) + " "
            + WidgetCopy.spokenNextDrop(forecast.nextWindow, now: entry.date, calendar: calendar)
    }

    private var logButton: some View {
        Button(intent: LogHeadacheIntent()) {
            Label(WidgetCopy.logHeadache, systemImage: "plus")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.onAccent)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 12)
                .frame(minHeight: 32)
                .background(Theme.accent, in: .capsule)
                .widgetAccentable()
        }
        .buttonStyle(.plain)
    }

    private func ahead(_ forecast: WidgetForecast) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            WidgetPlaceLine(forecast: forecast)
            MiniPressureChart(points: forecast.chart, window: forecast.nextWindow, unit: entry.unit)
                .frame(maxHeight: .infinity)
                .accessibilityHidden(true)
            Group {
                if let window = forecast.nextWindow {
                    Text(WidgetCopy.nextDrop(window, now: entry.date, calendar: calendar))
                        .foregroundStyle(Theme.ink)
                } else if forecast.headline != nil {
                    Text(WidgetCopy.noBigDrops)
                        .foregroundStyle(Theme.secondaryInk)
                }
            }
            .font(.caption.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .accessibilityHidden(true)
        }
    }
}

/// The next 24 hours as one line, with the next risk window shaded in its level's tint.
private struct MiniPressureChart: View {
    let points: [PressurePoint]
    let window: RiskWindow?
    let unit: PressureUnit
    @Environment(\.calendar) private var calendar

    var body: some View {
        let values = points.map { unit.value(fromHPa: $0.hPa) }
        let lo = values.min() ?? 0, hi = values.max() ?? 1
        let pad = max((hi - lo) * 0.2, unit.value(fromHPa: 0.5))
        Chart {
            if let band = band {
                RectangleMark(xStart: .value("Start", band.start), xEnd: .value("End", band.end))
                    .foregroundStyle(Theme.color(for: band.level).opacity(0.18))
            }
            ForEach(points, id: \.date) { point in
                LineMark(x: .value("Time", point.date), y: .value("Pressure", unit.value(fromHPa: point.hPa)))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(Theme.accent)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
            }
        }
        .chartYScale(domain: (lo - pad)...(hi + pad))
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks(values: .stride(by: .hour, count: 6)) { value in
                AxisGridLine().foregroundStyle(Theme.hairline)
                AxisValueLabel {
                    if let date = value.as(Date.self) {
                        Text(ClockFormat.string(date, "h a", calendar: calendar))
                            .font(.system(size: 9))
                            .foregroundStyle(Theme.secondaryInk)
                    }
                }
            }
        }
    }

    /// The part of the next window inside the chart, if any.
    private var band: (start: Date, end: Date, level: RiskLevel)? {
        guard let window, let first = points.first?.date, let last = points.last?.date else { return nil }
        let start = max(window.start, first), end = min(window.end, last)
        return start < end ? (start, end, window.peak) : nil
    }
}
