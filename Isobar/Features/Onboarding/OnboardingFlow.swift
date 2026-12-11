import SwiftUI
import IsobarCore

/// First launch: what Isobar does, which headaches you get, where you are, alerts, then the
/// paywall. Closing or buying on the paywall dismisses the cover, which ends onboarding.
struct OnboardingFlow: View {

    @Environment(RefreshCoordinator.self) private var coordinator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var state = OnboardingState()
    @State private var kinds: Set<String> = SnapshotStore.shared.headacheKinds
    @State private var location = LocationService()
    @State private var isWorking = false
    @ScaledMetric(relativeTo: .largeTitle) private var heroSize: CGFloat = 44

    var body: some View {
        Group {
            if state.step == .paywall {
                PaywallView(source: "onboarding")
            } else {
                page
            }
        }
        .background(Theme.background.ignoresSafeArea())
    }

    // MARK: Pages

    private var page: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                progress
                    .padding(.top, 4)
                content
                    .padding(.top, 20)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .accessibilityIdentifier("onboardingScroll")
        .safeAreaInset(edge: .bottom) { actions }
        .id(state.step)
        .transition(reduceMotion ? .opacity : .asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                                         removal: .opacity))
    }

    /// Four short bars, the current and past ones in brass.
    private var progress: some View {
        HStack(spacing: 6) {
            ForEach(0..<4, id: \.self) { index in
                Capsule()
                    .fill(index <= state.step.rawValue ? Theme.accent : Theme.hairline)
                    .frame(width: 28, height: 4)
            }
        }
        // Each page's title is a header, so VoiceOver users find their place without it.
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var content: some View {
        switch state.step {
        case .welcome: welcome
        case .kinds: kindsPage
        case .location: locationPage
        case .alerts: alertsPage
        case .paywall: EmptyView()
        }
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 18) {
            hero("gauge.with.dots.needle.33percent")
            title(OnboardingCopy.welcomeTitle, id: "onboardingTitle")
            bodyText(OnboardingCopy.welcomeBody)
                .accessibilityIdentifier("onboardingBody")
            Text(Disclaimer.text)
                .font(.footnote)
                .foregroundStyle(Theme.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)
                .accessibilityIdentifier("disclaimer")
        }
    }

    private var kindsPage: some View {
        VStack(alignment: .leading, spacing: 18) {
            hero("person.crop.circle.badge.questionmark")
            title(OnboardingCopy.kindsTitle, id: "onboardingKindsTitle")
            bodyText(String(localized: "Choose any that apply. You can still log any kind."))
            VStack(spacing: 10) {
                ForEach(HistoryCopy.kinds, id: \.self) { kind in kindRow(kind) }
            }
            .padding(.top, 6)
        }
    }

    private func kindRow(_ kind: String) -> some View {
        let selected = kinds.contains(kind)
        return Button {
            if selected { kinds.remove(kind) } else { kinds.insert(kind) }
        } label: {
            HStack(spacing: 14) {
                Image(systemName: selected ? "checkmark.square.fill" : "square")
                    .font(.title3)
                    .foregroundStyle(selected ? Theme.accent : Theme.secondaryInk)
                    .accessibilityHidden(true)
                Text(OnboardingCopy.kindTitle(kind))
                    .font(.body.weight(selected ? .semibold : .regular))
                    .foregroundStyle(Theme.ink)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .background(Theme.surface, in: .rect(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18)
                .strokeBorder(selected ? Theme.accent : Theme.hairline, lineWidth: selected ? 2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("onboardingKind-\(kind)")
    }

    private var locationPage: some View {
        VStack(alignment: .leading, spacing: 18) {
            hero("location.circle")
            title(OnboardingCopy.locationTitle, id: "onboardingLocationTitle")
            bodyText(OnboardingCopy.locationBody)
            if let problem = state.locationProblem {
                Text(problem)
                    .font(.footnote)
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if isWorking {
                ProgressView()
                    .frame(maxWidth: .infinity)
            }
            if state.searchingCity {
                CitySearch(location: location) { name, cell in
                    let coordinator = self.coordinator
                    Task { await coordinator.setLocation(cell: cell, placeName: name, isManual: true) }
                    go { $0.advance() }
                }
            }
        }
    }

    private var alertsPage: some View {
        VStack(alignment: .leading, spacing: 18) {
            hero("bell.badge")
            title(OnboardingCopy.alertsTitle, id: "onboardingAlertsTitle")
            bodyText(OnboardingCopy.alertsBody)
        }
    }

    // MARK: Actions

    @ViewBuilder
    private var actions: some View {
        VStack(spacing: 10) {
            switch state.step {
            case .welcome:
                primary(String(localized: "Continue"), id: "onboardingContinue") { go { $0.advance() } }
            case .kinds:
                primary(String(localized: "Continue"), id: "onboardingContinue") {
                    SnapshotStore.shared.update { $0.headacheKinds = kinds }
                    go { $0.advance() }
                }
            case .location:
                primary(String(localized: "Allow location"), id: "allowLocation") { Task { await allowLocation() } }
                    .disabled(isWorking)
                if !state.searchingCity {
                    secondary(String(localized: "Choose a city instead"), id: "chooseCity") {
                        go { $0.chooseCityInstead() }
                    }
                    .disabled(isWorking)
                }
                notNow { go { $0.advance() } }
            case .alerts:
                primary(String(localized: "Turn on alerts"), id: "turnOnAlerts") {
                    Task {
                        // Moves on once the user answers; a grant then replans the alerts.
                        await coordinator.requestAlertPermission { _ in go { $0.advance() } }
                    }
                }
                notNow { go { $0.advance() } }
            case .paywall:
                EmptyView()
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 14)
        .padding(.bottom, 6)
        // Solid, not a fade: text scrolling under the buttons is hidden, never half-faded.
        .background {
            Theme.background
                .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
                .ignoresSafeArea()
        }
    }

    private func allowLocation() async {
        isWorking = true
        defer { isWorking = false }
        guard await location.authorize() else {
            go { $0.locationAnswered(.denied) }
            return
        }
        guard let (cell, name) = await location.currentCell() else {
            go { $0.locationAnswered(.unavailable) }
            return
        }
        // The forecast loads behind the remaining pages.
        let coordinator = self.coordinator
        Task { await coordinator.setLocation(cell: cell, placeName: name, isManual: false) }
        go { $0.locationAnswered(.found) }
    }

    private func go(_ change: (inout OnboardingState) -> Void) {
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.35)) { change(&state) }
    }

    // MARK: Pieces

    private func hero(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: heroSize, weight: .light))
            .foregroundStyle(Theme.accent)
            .accessibilityHidden(true)
    }

    private func title(_ text: String, id: String) -> some View {
        Text(text)
            .font(.largeTitle.weight(.semibold))
            .foregroundStyle(Theme.ink)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier(id)
    }

    private func bodyText(_ text: String) -> some View {
        Text(text)
            .font(.body)
            .foregroundStyle(Theme.secondaryInk)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func primary(_ title: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title) }
            .buttonStyle(PrimaryButtonStyle())
            .accessibilityShowsLargeContentViewer()
            .accessibilityIdentifier(id)
    }

    private func secondary(_ title: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title) }
            .buttonStyle(QuietButtonStyle())
            .accessibilityShowsLargeContentViewer()
            .accessibilityIdentifier(id)
    }

    private func notNow(action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text("Not now")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.secondaryInk)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityShowsLargeContentViewer()
        .accessibilityIdentifier("notNow")
    }
}
