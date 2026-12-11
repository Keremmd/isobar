import SwiftUI
import WidgetKit
import IsobarCore

/// The circular lock-screen widget: a Low→High gauge of the headline risk, the level's symbol
/// and word in the middle. Draws only in the system's foreground, so it reads in vibrant mode.
struct LockCircularView: View {
    let entry: PressureEntry
    @Environment(\.calendar) private var calendar

    var body: some View {
        if !entry.isPro {
            gauge(.moderate)
                .proLocked(true, compact: true)
        } else if let forecast = entry.forecast, let headline = forecast.headline {
            gauge(headline.level)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(spoken(forecast))
        } else {
            message(entry.forecast == nil ? WidgetCopy.needsLocation : WidgetCopy.needsUpdate)
        }
    }

    private func gauge(_ level: RiskLevel) -> some View {
        Gauge(value: Double(level.rawValue), in: 0...2) {
            Text(String(localized: "Risk"))
        } currentValueLabel: {
            VStack(spacing: 0) {
                Image(systemName: Theme.symbol(for: level))
                    .font(.subheadline.weight(.semibold))
                Text(level.title)
                    .font(.caption2.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
            .frame(maxWidth: 36)
            // Text styles follow the reader's size; the gauge's middle holds about this much.
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        } minimumValueLabel: {
            Text(String(localized: "Lo"))
        } maximumValueLabel: {
            Text(String(localized: "Hi"))
        }
        .gaugeStyle(.accessoryCircular)
        .widgetAccentable()
    }

    private func spoken(_ forecast: WidgetForecast) -> String {
        [WidgetCopy.spokenRisk(forecast, calendar: calendar), forecast.updatedAgo.map { "\($0)." }]
            .compactMap { $0 }
            .joined(separator: " ")
    }

    /// No room for the sentence: an icon and "Open Isobar", with the whole sentence spoken.
    private func message(_ text: String) -> some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 2) {
                Image(systemName: entry.forecast == nil ? "location" : "arrow.clockwise")
                    .font(.footnote.weight(.semibold))
                Text(String(localized: "Open Isobar"))
                    .font(.caption2.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
            }
            .padding(.horizontal, 6)
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        }
        .widgetAccentable()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }
}

/// The rectangular lock-screen widget: "↓ Drop Tue 2 PM · Moderate", or "No big drops ahead"
/// and the current pressure.
struct LockRectangularView: View {
    let entry: PressureEntry
    @Environment(\.calendar) private var calendar

    var body: some View {
        if !entry.isPro {
            layout(entry.forecast ?? PressureEntry.sample(date: entry.date, isPro: false).forecast!)
                .proLocked(true, compact: true)
        } else if let forecast = entry.forecast {
            layout(forecast)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(spoken(forecast))
        } else {
            Text(WidgetCopy.needsLocation)
                .font(.headline)
                .lineLimit(3)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .widgetAccentable()
        }
    }

    private func layout(_ forecast: WidgetForecast) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Group {
                if let window = forecast.nextWindow {
                    Text(WidgetCopy.nextDrop(window, now: entry.date, calendar: calendar))
                } else if forecast.headline != nil {
                    Text(WidgetCopy.noBigDrops)
                } else {
                    Text(WidgetCopy.needsUpdate)
                }
            }
            .font(.headline)
            .lineLimit(1)
            .minimumScaleFactor(0.65)
            .widgetAccentable()
            HStack(spacing: 4) {
                Text(entry.unit.format(forecast.hPa))
                if let trend = forecast.trend {
                    Image(systemName: trend.symbolName)
                }
            }
            .font(.subheadline)
            if let age = forecast.updatedAgo {
                Text(age)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func spoken(_ forecast: WidgetForecast) -> String {
        guard forecast.headline != nil else { return WidgetCopy.summary(forecast, unit: entry.unit, calendar: calendar) }
        return WidgetCopy.spokenNextDrop(forecast.nextWindow, now: entry.date, calendar: calendar) + " "
            + WidgetCopy.summary(forecast, unit: entry.unit, calendar: calendar)
    }
}
