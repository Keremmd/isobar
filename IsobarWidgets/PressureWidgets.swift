import WidgetKit
import SwiftUI

/// Hourly entries from the cached snapshot in the App Group; never touches the network.
struct PressureTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> PressureEntry {
        .sample(date: Date(), isPro: true)
    }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (PressureEntry) -> Void) {
        let result = Self.build(now: Date())
        if context.isPreview, let first = result.entries.first, first.forecast == nil {
            // The widget gallery before the app has a location: show what the widget looks like.
            completion(.sample(date: first.date, isPro: first.isPro))
        } else {
            completion(result.entries[0])
        }
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<PressureEntry>) -> Void) {
        let result = Self.build(now: Date())
        completion(Timeline(entries: result.entries, policy: result.reload.policy))
    }

    private static func build(now: Date) -> WidgetTimeline.Result {
        let store = SnapshotStore.shared
        return WidgetTimeline.build(snapshot: store.snapshot, isPro: store.isPro, unit: store.unit, now: now)
    }
}

private extension WidgetTimeline.Reload {
    var policy: TimelineReloadPolicy {
        switch self {
        case .atEnd: .atEnd
        case .never: .never
        case .after(let date): .after(date)
        }
    }
}

struct SmallPressureWidget: Widget {
    static let kind = "com.isobar.widget.small"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: PressureTimelineProvider()) { entry in
            SmallPressureView(entry: entry)
                .containerBackground(Theme.surface, for: .widget)
        }
        .configurationDisplayName(String(localized: "Pressure"))
        .description(String(localized: "Pressure, its trend and the risk for the next 12 hours."))
        .supportedFamilies([.systemSmall])
    }
}

struct MediumPressureWidget: Widget {
    static let kind = "com.isobar.widget.medium"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: PressureTimelineProvider()) { entry in
            MediumPressureView(entry: entry)
                .containerBackground(Theme.surface, for: .widget)
        }
        .configurationDisplayName(String(localized: "Pressure & Alerts"))
        .description(String(localized: "The next 24 hours of pressure, the next drop, and a button to log a headache. Isobar Pro."))
        .supportedFamilies([.systemMedium])
    }
}

struct LockCircularWidget: Widget {
    static let kind = "com.isobar.widget.lockCircular"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: PressureTimelineProvider()) { entry in
            LockCircularView(entry: entry)
                .containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName(String(localized: "Risk Gauge"))
        .description(String(localized: "The pressure change risk for the next 12 hours, from low to high. Isobar Pro."))
        .supportedFamilies([.accessoryCircular])
    }
}

struct LockRectangularWidget: Widget {
    static let kind = "com.isobar.widget.lockRectangular"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: PressureTimelineProvider()) { entry in
            LockRectangularView(entry: entry)
                .containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName(String(localized: "Next Drop"))
        .description(String(localized: "When the next big pressure drop starts, to plan ahead. Isobar Pro."))
        .supportedFamilies([.accessoryRectangular])
    }
}
