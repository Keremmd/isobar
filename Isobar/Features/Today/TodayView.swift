import SwiftUI
import SwiftData
import IsobarCore

/// The one scrolling page: where, how much, which way, how risky, the chart, and what to do.
struct TodayView: View {
    @Environment(RefreshCoordinator.self) private var coordinator
    @Environment(Store.self) private var store
    @Environment(SensorService.self) private var sensor
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.calendar) private var calendar
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.scenePhase) private var scenePhase
    @State private var headacheQuery = QueryGeneration()
    @ScaledMetric(relativeTo: .largeTitle) private var readingSize: CGFloat = 84
    @State private var unit: PressureUnit = SnapshotStore.shared.unit
    @State private var sheet: TodaySheet?
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false

    private enum TodaySheet: Identifiable {
        /// The paywall, with where it was opened from.
        case upgrade(String), log, settings, history
        var id: String {
            switch self {
            case .upgrade(let source): "upgrade-\(source)"
            case .log: "log"
            case .settings: "settings"
            case .history: "history"
            }
        }

        #if DEBUG
        /// `-openSheet log|history|settings|paywall`.
        init?(debugName: String) {
            switch debugName {
            case "log": self = .log
            case "history": self = .history
            case "settings": self = .settings
            case "paywall": self = .upgrade("debug")
            default: return nil
            }
        }
        #endif
    }

    var body: some View {
        TimelineView(.everyMinute) { context in
            ScrollView {
                // Re-keyed on every return to the foreground, so entries the widget or the
                // control saved in another process are fetched again.
                HeadacheReader { headaches in
                    content(now: Self.clock(context.date), headaches: headaches)
                }
                .id(headacheQuery.value)
                    .padding(.horizontal, 20)
                    .padding(.top, 4)
                    .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            .refreshable { await coordinator.refresh(reason: .userPull) }
        }
        .background(Theme.background.ignoresSafeArea())
        .safeAreaInset(edge: .bottom) {
            if coordinator.state != .needsLocation { logButton }
        }
        // Settings can change the unit without changing the snapshot.
        .sheet(item: $sheet, onDismiss: { unit = SnapshotStore.shared.unit }) { sheetContent($0) }
        .fullScreenCover(isPresented: Binding(get: { !hasCompletedOnboarding },
                                              set: { if !$0 { hasCompletedOnboarding = true } })) {
            OnboardingFlow()
        }
        .onChange(of: coordinator.snapshot) { unit = SnapshotStore.shared.unit }
        .onChange(of: scenePhase) { old, new in headacheQuery.scenePhaseChanged(from: old, to: new) }
        .onOpenURL { url in
            guard DeepLink(url: url) == .pro, !store.isPro, hasCompletedOnboarding else { return }
            sheet = .upgrade("widget")
        }
        #if DEBUG
        .task {
            guard hasCompletedOnboarding else { return }
            sheet = DebugLaunch.openSheet.flatMap(TodaySheet.init(debugName:))
        }
        #endif
    }

    /// The timeline's minute, or the `-debugNow` instant in DEBUG builds.
    private static func clock(_ date: Date) -> Date {
        #if DEBUG
        DebugLaunch.now ?? date
        #else
        date
        #endif
    }

    // MARK: States

    @ViewBuilder
    private func content(now: Date, headaches: [HeadacheEntry]) -> some View {
        if coordinator.state == .needsLocation {
            NeedsLocationCard()
                .padding(.top, 56)
        } else if let snapshot = coordinator.snapshot {
            forecast(snapshot, now: now, headaches: headaches)
        } else if case .failed(let message) = coordinator.state {
            unavailable(message)
        } else {
            loading
        }
    }

    private var loading: some View {
        VStack(spacing: 14) {
            ProgressView()
            Text("Reading the pressure forecast…")
                .font(.subheadline)
                .foregroundStyle(Theme.secondaryInk)
        }
        .frame(maxWidth: .infinity, minHeight: 420)
    }

    private func unavailable(_ message: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(Theme.secondaryInk)
                .accessibilityHidden(true)
            Text(String(localized: "No forecast yet"))
                .font(.title3.weight(.semibold))
                .foregroundStyle(Theme.ink)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(Theme.secondaryInk)
                .multilineTextAlignment(.center)
            Button(String(localized: "Try again")) {
                Task { await coordinator.refresh(reason: .userPull) }
            }
            .buttonStyle(QuietButtonStyle())
            .frame(maxWidth: 220)
        }
        .frame(maxWidth: .infinity, minHeight: 420)
    }

    // MARK: Forecast

    private func forecast(_ snapshot: ForecastSnapshot, now: Date, headaches: [HeadacheEntry]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            header(snapshot, now: now)
            reading(snapshot, now: now)
                .padding(.top, 8)
            risk(snapshot)
                .padding(.top, 22)
            chart(snapshot, now: now, headaches: headaches)
                .padding(.top, 36)
            details(snapshot, loggedCount: headaches.count)
                .padding(.top, 32)
            AttributionFooter(isSampleData: snapshot.isSampleData == true)
                .padding(.top, 28)
        }
    }

    private func header(_ snapshot: ForecastSnapshot, now: Date) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(snapshot.placeName)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                if let status = status(snapshot, now: now) {
                    Text(status)
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryInk)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            HStack(spacing: 0) {
                headerButton(String(localized: "History"), symbol: "clock.arrow.circlepath", to: .history)
                headerButton(String(localized: "Settings"), symbol: "gearshape", to: .settings)
            }
            .padding(.top, -8)
            .padding(.trailing, -10)
        }
    }

    private func headerButton(_ title: String, symbol: String, to destination: TodaySheet) -> some View {
        Button { sheet = destination } label: {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(Theme.secondaryInk)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityLabel(title)
        .accessibilityShowsLargeContentViewer {
            Label(title, systemImage: symbol)
        }
    }

    private func status(_ snapshot: ForecastSnapshot, now: Date) -> String? {
        switch coordinator.state {
        case .loading: String(localized: "Updating…")
        case .failed(let message): message
        default: TodayCopy.updatedAgo(fetchedAt: snapshot.fetchedAt, now: now)
        }
    }

    private func reading(_ snapshot: ForecastSnapshot, now: Date) -> some View {
        let trend = PressureTrend.compute(series: snapshot.series, now: now)
        let value = unit.formatValue(snapshot.currentHPa)
        return VStack(alignment: .leading, spacing: 4) {
            // One text run, value and unit together, so they scale, wrap and scroll as one.
            (Text(value)
                .font(Theme.reading(size: readingSize))
                .tracking(-readingSize * 0.025)
                .foregroundStyle(Theme.ink)
             + Text(verbatim: "  \(unit.rawValue)")
                .font(.title2)
                .foregroundStyle(Theme.secondaryInk))
                .contentTransition(.numericText(value: snapshot.currentHPa))
                .animation(reduceMotion ? nil : .smooth(duration: 0.6), value: snapshot.currentHPa)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
            if let trend {
                Label(trend.title, systemImage: trend.symbolName)
                    .font(.title3)
                    .foregroundStyle(Theme.secondaryInk)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(pressureLabel(value: value, trend: trend))
    }

    private func pressureLabel(value: String, trend: PressureTrend?) -> String {
        let reading = String(localized: "Pressure \(value) \(TodayCopy.spokenName(unit))")
        guard let trend else { return reading }
        return "\(reading), \(trend.title)"
    }

    private func risk(_ snapshot: ForecastSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            RiskBadge(level: snapshot.headline.level, start: snapshot.headline.start)
            Text(TodayCopy.detail(headline: snapshot.headline, windows: snapshot.windows, unit: unit, calendar: calendar))
                .font(.body)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("riskDetail")
            if snapshot.personalThreshold != nil {
                Label(String(localized: "Using your personal threshold"), systemImage: "person.crop.circle")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryInk)
            }
        }
    }

    private func chart(_ snapshot: ForecastSnapshot, now: Date, headaches: [HeadacheEntry]) -> some View {
        let data = PressureChartData(series: snapshot.series, personalThreshold: snapshot.personalThreshold,
                                     headaches: headaches.map(\.date), now: now, isPro: store.isPro,
                                     unit: unit, calendar: calendar)
        let header = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
        return VStack(alignment: .leading, spacing: 14) {
            header {
                Text(String(localized: "Pressure"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? nil : .infinity, alignment: .leading)
                Text(store.isPro ? String(localized: "48 hours ahead, 7 days back") : String(localized: "24 hours ahead"))
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryInk)
            }
            // Plot text can't reflow, so it stops growing at xxLarge; the chart's spoken
            // summary and Audio Graph carry the same content at any size.
            PressureChart(data: data, onUpgrade: { sheet = .upgrade("chart") })
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            if !store.isPro {
                Button { sheet = .upgrade("chart") } label: {
                    Label(String(localized: "See 48 hours with Pro"), systemImage: "lock.fill")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .trailing)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func details(_ snapshot: ForecastSnapshot, loggedCount: Int) -> some View {
        VStack(spacing: 0) {
            ThresholdRow(threshold: snapshot.personalThreshold, isPro: store.isPro, loggedCount: loggedCount,
                         unit: unit, onUpgrade: { sheet = .upgrade("threshold") })
                .padding(.horizontal, 18)
                .padding(.vertical, 16)
            if sensor.isAvailable {
                Divider()
                    .overlay(Theme.hairline)
                    .padding(.leading, 18)
                SensorCard(unit: unit)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 16)
            }
        }
        .background(Theme.surface, in: .rect(cornerRadius: 22))
        .clipShape(.rect(cornerRadius: 22))
    }

    // MARK: Actions

    private var logButton: some View {
        Button { sheet = .log } label: {
            Label(String(localized: "Log headache"), systemImage: "plus")
        }
        .buttonStyle(PrimaryButtonStyle())
        // Pinned over the content, so it stops growing at the first accessibility size;
        // a long press shows it large.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityShowsLargeContentViewer()
        .accessibilityIdentifier("logHeadache")
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .padding(.bottom, 6)
        .background {
            LinearGradient(stops: [.init(color: Theme.background.opacity(0), location: 0),
                                   .init(color: Theme.background, location: 0.4)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        }
    }

    @ViewBuilder
    private func sheetContent(_ sheet: TodaySheet) -> some View {
        switch sheet {
        case .log: LogHeadacheSheet()
        case .history: HistoryView(unit: unit, onUpgrade: { self.sheet = .upgrade($0) })
        case .settings: SettingsView()
        case .upgrade(let source): PaywallView(source: source)
        }
    }
}
