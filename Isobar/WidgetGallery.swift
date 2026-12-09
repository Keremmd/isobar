#if DEBUG
import SwiftUI
import IsobarCore

/// `-widgetGallery`: every widget view at its family's real size (systemSmall 170×170,
/// systemMedium 364×170, accessoryCircular 76×76, accessoryRectangular 172×76), built from the
/// app's snapshot through `WidgetTimeline` exactly as the widget extension builds it.
struct WidgetGallery: View {
    let mode: String
    @Environment(RefreshCoordinator.self) private var coordinator

    private struct Sample: Identifiable {
        let title: String
        let entry: PressureEntry
        var id: String { title }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ForEach(samples) { section($0) }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
        .background(Theme.background.ignoresSafeArea())
    }

    private var samples: [Sample] {
        let snapshot = coordinator.snapshot
        let unit = SnapshotStore.shared.unit
        func entry(_ snapshot: ForecastSnapshot?, isPro: Bool, at now: Date) -> PressureEntry {
            WidgetTimeline.build(snapshot: snapshot, isPro: isPro, unit: unit, now: now).entries[0]
        }
        let now = Date()
        switch mode {
        case "free":
            return [Sample(title: "Free", entry: entry(snapshot, isPro: false, at: now))]
        case "empty-stale":
            let stale = (snapshot?.fetchedAt ?? now).addingTimeInterval(15 * 3600)
            return [Sample(title: "No snapshot (Pro)", entry: entry(nil, isPro: true, at: now)),
                    Sample(title: "Stale (Pro)", entry: entry(snapshot, isPro: true, at: stale))]
        default:
            return [Sample(title: "Pro", entry: entry(snapshot, isPro: true, at: now))]
        }
    }

    private func section(_ sample: Sample) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: sample.title)
                .font(.headline)
                .foregroundStyle(Theme.ink)
            HStack(alignment: .top, spacing: 12) {
                home(SmallPressureView(entry: sample.entry), width: 170)
                lockScreen(sample.entry)
            }
            home(MediumPressureView(entry: sample.entry), width: 364)
        }
    }

    /// A home-screen tile: the widget surface and the system's 16 pt content margins.
    private func home(_ content: some View, width: CGFloat) -> some View {
        content
            .padding(16)
            .frame(width: width, height: 170)
            .background(Theme.surface)
            .clipShape(.rect(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Theme.hairline))
    }

    /// Both lock-screen widgets on a dark wallpaper in the system's white foreground.
    private func lockScreen(_ entry: PressureEntry) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            LockCircularView(entry: entry)
                .frame(width: 76, height: 76)
            LockRectangularView(entry: entry)
                .frame(width: 172, height: 76)
        }
        .padding(8)
        .frame(height: 170, alignment: .top)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .background(LinearGradient(colors: [Color(red: 0.16, green: 0.22, blue: 0.33), Color(red: 0.05, green: 0.07, blue: 0.12)],
                                   startPoint: .top, endPoint: .bottom),
                    in: .rect(cornerRadius: 22, style: .continuous))
    }
}
#endif
