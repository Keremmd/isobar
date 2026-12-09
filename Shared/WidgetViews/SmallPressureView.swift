import SwiftUI
import WidgetKit
import IsobarCore

/// The free home-screen widget: the reading, its trend and the headline risk.
struct SmallPressureView: View {
    let entry: PressureEntry
    @Environment(\.calendar) private var calendar

    var body: some View {
        if let forecast = entry.forecast {
            VStack(alignment: .leading, spacing: 0) {
                WidgetPlaceLine(forecast: forecast)
                Text(entry.unit.formatValue(forecast.hPa))
                    .font(Theme.reading(size: 44))
                    .tracking(-1.1)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.top, 2)
                WidgetUnitLine(forecast: forecast, unit: entry.unit)
                Spacer(minLength: 6)
                WidgetRiskLabel(forecast: forecast)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(WidgetCopy.summary(forecast, unit: entry.unit, calendar: calendar))
        } else {
            WidgetMessage(text: WidgetCopy.needsLocation, symbol: "location")
        }
    }
}
