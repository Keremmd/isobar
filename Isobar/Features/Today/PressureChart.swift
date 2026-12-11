import SwiftUI
import Charts
import IsobarCore

/// Past and forecast pressure with per-hour risk bands, a brass "Now" rule and logged
/// headaches as rings. Free users see the next 24 hours and a locked 24–48 h plate.
struct PressureChart: View {
    let data: PressureChartData
    let onUpgrade: () -> Void

    @Environment(\.calendar) private var calendar
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var height: CGFloat = 220
    @State private var revealed = false
    /// The leading edge of the visible range while Pro scrolls through the week.
    @State private var scrollX: Date

    init(data: PressureChartData, onUpgrade: @escaping () -> Void) {
        self.data = data
        self.onUpgrade = onUpgrade
        _scrollX = State(initialValue: data.initialScroll)
    }

    var body: some View {
        chart
            .chartXScale(domain: data.xDomain)
            .chartYScale(domain: data.yDomain)
            .chartXAxis { xAxis }
            .chartYAxis { yAxis }
            .chartLegend(.hidden)
            .modifier(ScrollWhenLong(data: data, position: $scrollX))
            .frame(height: min(height, 320))
            .mask(alignment: .leading) {
                Rectangle().scaleEffect(x: revealed || reduceMotion ? 1 : 0, anchor: .leading)
            }
            .opacity(revealed ? 1 : 0)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(data.summary)
            .accessibilityChartDescriptor(PressureChartDescriptor(data: data, calendar: calendar))
            .chartOverlay { proxy in lockedPlate(proxy) }
            .onAppear {
                guard !revealed else { return }
                withAnimation(reduceMotion ? .easeOut(duration: 0.25) : .easeOut(duration: 0.9)) { revealed = true }
            }
    }

    // MARK: Marks

    private var chart: some View {
        Chart {
            ForEach(data.bands) { band in
                RectangleMark(xStart: .value("Start", band.start), xEnd: .value("End", band.end))
                    .foregroundStyle(Theme.color(for: band.level).opacity(0.16))
                    .annotation(position: .overlay, alignment: .topLeading, spacing: 0) { context in
                        // Labelled only when the band is wide enough for its word.
                        ViewThatFits(in: .horizontal) {
                            bandLabel(band.level)
                            Color.clear.frame(width: 0, height: 0)
                        }
                        .frame(width: context.targetSize.width, alignment: .leading)
                    }
            }

            ForEach(data.points) { point in
                AreaMark(x: .value("Time", point.date),
                         yStart: .value("Floor", data.yDomain.lowerBound),
                         yEnd: .value("Pressure", point.value),
                         series: .value("Run", point.run))
                    .foregroundStyle(LinearGradient(colors: [Theme.ink.opacity(point.isForecast ? 0.12 : 0.06), .clear],
                                                    startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.monotone)
                LineMark(x: .value("Time", point.date), y: .value("Pressure", point.value),
                         series: .value("Run", point.run))
                    .foregroundStyle(point.isForecast ? Theme.ink : Theme.secondaryInk)
                    .lineStyle(StrokeStyle(lineWidth: point.isForecast ? 2.25 : 1.75, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.monotone)
            }

            RuleMark(x: .value("Now", data.now))
                .foregroundStyle(Theme.accent.opacity(0.8))
                .lineStyle(StrokeStyle(lineWidth: 1))
                .annotation(position: .overlay, alignment: .top, spacing: 0) {
                    Text("Now")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Theme.background, in: .capsule)
                        .fixedSize()
                }

            ForEach(data.headaches) { headache in
                PointMark(x: .value("Time", headache.date), y: .value("Pressure", headache.value))
                    .symbol { HeadacheMark() }
            }

            if let value = data.nowValue {
                PointMark(x: .value("Now", data.now), y: .value("Pressure", value))
                    .symbol {
                        Circle()
                            .fill(Theme.accent)
                            .frame(width: 9, height: 9)
                            .background(Circle().fill(Theme.background).frame(width: 15, height: 15))
                    }
            }
        }
    }

    private func bandLabel(_ level: RiskLevel) -> some View {
        Label(level.title, systemImage: Theme.symbol(for: level))
            .labelStyle(.titleAndIcon)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(Theme.color(for: level))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 5)
            .padding(.top, 26)
    }

    // MARK: Axes

    private var xAxis: some AxisContent {
        AxisMarks(preset: .extended, values: sixHourMarks) { value in
            if let date = value.as(Date.self) {
                let hour = calendar.component(.hour, from: date)
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                    .foregroundStyle(Theme.hairline)
                // A label centred within 3 hours of either visible end would be cut off.
                let shown = visibleRange
                let clear = shown.lowerBound.addingTimeInterval(3 * 3600)...shown.upperBound.addingTimeInterval(-3 * 3600)
                if (hour == 0 || hour == 12) && clear.contains(date) {
                    AxisValueLabel(centered: false, anchor: .top) {
                        Text(hour == 0 ? ClockFormat.string(date, "EEE", calendar: calendar)
                                       : String(localized: "Noon"))
                            .font(.caption2)
                            .foregroundStyle(Theme.secondaryInk)
                    }
                }
            }
        }
    }

    /// The whole domain, or the part on screen while Pro scrolls.
    private var visibleRange: ClosedRange<Date> {
        guard data.isScrollable else { return data.xDomain }
        return scrollX...scrollX.addingTimeInterval(data.visibleLength)
    }

    /// Local 12 AM, 6 AM, 12 PM and 6 PM across the domain.
    private var sixHourMarks: [Date] {
        var marks: [Date] = []
        var date = calendar.startOfDay(for: data.xDomain.lowerBound)
        while date <= data.xDomain.upperBound {
            if date >= data.xDomain.lowerBound { marks.append(date) }
            guard let next = calendar.date(byAdding: .hour, value: 6, to: date) else { break }
            date = next
        }
        return marks
    }

    private var yAxis: some AxisContent {
        AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { value in
            AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 3]))
                .foregroundStyle(Theme.hairline)
            AxisValueLabel {
                if let v = value.as(Double.self) {
                    Text(data.axisLabel(v))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(Theme.secondaryInk)
                }
            }
        }
    }

    // MARK: Locked range

    @ViewBuilder
    private func lockedPlate(_ proxy: ChartProxy) -> some View {
        GeometryReader { geo in
            if let locked = data.lockedRange, let anchor = proxy.plotFrame,
               let x0 = proxy.position(forX: locked.lowerBound), let x1 = proxy.position(forX: locked.upperBound) {
                let plot = geo[anchor]
                let rect = CGRect(x: plot.minX + x0, y: plot.minY, width: max(0, x1 - x0), height: plot.height)
                Button(action: onUpgrade) {
                    Image(systemName: "lock.fill")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                        .frame(width: rect.width, height: rect.height)
                        .background(Hatching().foregroundStyle(Theme.hairline))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                // The plot can't grow with the reader's text size, so the words live in
                // TodayView's "See 48 hours with Pro" button below the chart; this plate is
                // only a larger tap target for it.
                .accessibilityHidden(true)
                .position(x: rect.midX, y: rect.midY)
                .opacity(revealed ? 1 : 0)
            }
        }
    }
}

/// Fine diagonal lines: forecast that exists but is not shown.
private struct Hatching: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let step: CGFloat = 7
        var x = rect.minX - rect.height
        while x < rect.maxX {
            path.move(to: CGPoint(x: x, y: rect.maxY))
            path.addLine(to: CGPoint(x: x + rect.height, y: rect.minY))
            x += step
        }
        return path.strokedPath(StrokeStyle(lineWidth: 1)).intersection(Path(rect))
    }
}

/// A logged headache: a ring on the line, distinct from the solid "now" dot.
private struct HeadacheMark: View {
    var body: some View {
        Circle()
            .strokeBorder(Theme.ink, lineWidth: 2)
            .background(Circle().fill(Theme.background))
            .frame(width: 11, height: 11)
    }
}

/// Pro scrolls through seven days, opening on the last 24 hours and the 48 ahead.
private struct ScrollWhenLong: ViewModifier {
    let data: PressureChartData
    @Binding var position: Date

    func body(content: Content) -> some View {
        if data.isScrollable {
            content
                .chartScrollableAxes(.horizontal)
                .chartXVisibleDomain(length: data.visibleLength)
                .chartScrollPosition(x: $position)
        } else {
            content
        }
    }
}
