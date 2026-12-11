import SwiftUI
import IsobarCore

/// Live reading from the iPhone's barometer. Hidden on devices without one.
struct SensorCard: View {
    let unit: PressureUnit
    @Environment(SensorService.self) private var sensor
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if sensor.isAvailable {
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
            layout {
                VStack(alignment: .leading, spacing: 2) {
                    Text("iPhone barometer")
                        .font(.body)
                        .foregroundStyle(Theme.ink)
                    Text("Live, at your altitude")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryInk)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Group {
                    if let hPa = sensor.hPa {
                        Text(unit.format(hPa))
                            .contentTransition(.numericText(value: hPa))
                            .animation(reduceMotion ? nil : .smooth, value: hPa)
                    } else {
                        Text("Reading…")
                            .foregroundStyle(Theme.secondaryInk)
                    }
                }
                .font(.body.monospacedDigit().weight(.medium))
                .foregroundStyle(Theme.ink)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spokenLabel)
            .onAppear { sensor.start() }
            .onDisappear { sensor.stop() }
        }
    }

    /// "iPhone barometer, live, at your altitude, 29.78 inches": the unit spoken, not "inHg"
    /// read letter by letter.
    private var spokenLabel: String {
        let reading = sensor.hPa.map { "\(unit.formatValue($0)) \(unit.spokenName)" } ?? String(localized: "Reading…")
        return String(localized: "iPhone barometer, live, at your altitude, \(reading)")
    }
}
