import SwiftUI
import WidgetKit
import IsobarCore

/// The headline risk in two short lines, "! Moderate risk" over "from 2 PM": symbol, word and
/// tint together, never colour alone. Once the cached forecast has run out, the update prompt.
struct WidgetRiskLabel: View {
    let forecast: WidgetForecast
    @Environment(\.calendar) private var calendar

    var body: some View {
        if let headline = forecast.headline {
            VStack(alignment: .leading, spacing: 1) {
                Label {
                    Text(String(localized: "\(headline.level.title) risk"))
                } icon: {
                    Image(systemName: Theme.symbol(for: headline.level))
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.color(for: headline.level))
                .widgetAccentable()
                if headline.level != .low, let start = headline.start {
                    Text(String(localized: "from \(ClockFormat.string(start, "h a", calendar: calendar))"))
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryInk)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        } else {
            Text(WidgetCopy.needsUpdate)
                .font(.caption)
                .foregroundStyle(Theme.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// The line above the reading: where, or how old the forecast is once that matters more.
struct WidgetPlaceLine: View {
    let forecast: WidgetForecast

    var body: some View {
        Group {
            if let age = forecast.updatedAgo {
                Label(age, systemImage: "clock")
            } else {
                Text(forecast.placeName)
            }
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(Theme.secondaryInk)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
}

/// "inHg  ↘ falling" under the reading.
struct WidgetUnitLine: View {
    let forecast: WidgetForecast
    let unit: PressureUnit

    var body: some View {
        HStack(spacing: 6) {
            Text(verbatim: unit.rawValue)
            if let trend = forecast.trend {
                Label(trend.title, systemImage: trend.symbolName)
                    .labelStyle(.titleAndIcon)
            }
        }
        .font(.caption)
        .foregroundStyle(Theme.secondaryInk)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
}

/// A home-screen widget's message in place of data, e.g. "Open Isobar to set your location."
struct WidgetMessage: View {
    let text: String
    let symbol: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(Theme.accent)
                .widgetAccentable()
            Text(text)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }
}

extension View {
    /// A Pro widget for a free user: its real layout, redacted and blurred, under
    /// "Unlock with Pro", opening the paywall when tapped.
    @ViewBuilder
    func proLocked(_ locked: Bool, compact: Bool = false) -> some View {
        if locked {
            redacted(reason: .placeholder)
                .blur(radius: compact ? 2 : 3)
                .accessibilityHidden(true)
                .overlay { ProLockBadge(compact: compact) }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(WidgetCopy.unlock)
                .widgetURL(URL(string: "isobar://pro"))
        } else {
            self
        }
    }
}

private struct ProLockBadge: View {
    let compact: Bool

    var body: some View {
        if compact {
            VStack(spacing: 1) {
                Image(systemName: "lock.fill")
                    .font(.footnote.weight(.semibold))
                Text(WidgetCopy.unlock)
                    .font(.caption2.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
            }
            .padding(.horizontal, 6)
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .widgetAccentable()
        } else {
            Label(WidgetCopy.unlock, systemImage: "lock.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.onAccent)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Theme.accent, in: .capsule)
                .widgetAccentable()
        }
    }
}
