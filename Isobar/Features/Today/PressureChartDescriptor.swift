import SwiftUI
import Accessibility

/// Audio Graph and VoiceOver chart details for the Today chart.
struct PressureChartDescriptor: AXChartDescriptorRepresentable {
    let data: PressureChartData
    let calendar: Calendar

    func makeChartDescriptor() -> AXChartDescriptor {
        let calendar = self.calendar
        let unit = data.unit
        let name = TodayCopy.spokenName(unit)
        let points = data.points.reduce(into: [PressureChartData.Point]()) { kept, point in
            if kept.last?.date != point.date { kept.append(point) }
        }
        let xAxis = AXNumericDataAxisDescriptor(
            title: String(localized: "Time"),
            range: data.xDomain.lowerBound.timeIntervalSince1970...data.xDomain.upperBound.timeIntervalSince1970,
            gridlinePositions: []) { seconds in
                ClockFormat.string(Date(timeIntervalSince1970: seconds), "EEEE h a", calendar: calendar)
            }
        let yAxis = AXNumericDataAxisDescriptor(
            title: String(localized: "Pressure"),
            range: data.yDomain,
            gridlinePositions: []) { [data] value in
                "\(data.axisLabel(value, precise: true)) \(name)"
            }
        let series = AXDataSeriesDescriptor(
            name: String(localized: "Pressure"),
            isContinuous: true,
            dataPoints: points.map { AXDataPoint(x: $0.date.timeIntervalSince1970, y: $0.value) })
        return AXChartDescriptor(title: String(localized: "Pressure forecast"), summary: data.summary,
                                 xAxis: xAxis, yAxis: yAxis, additionalAxes: [], series: [series])
    }

    func updateChartDescriptor(_ descriptor: AXChartDescriptor) {}
}
