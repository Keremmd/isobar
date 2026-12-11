import SwiftUI
import StoreKit
import IsobarCore

/// Units, alerts, location, subscription and the legal pages. Every change is stored at once
/// and recomputed from stored samples (no forecast call); a new location goes through
/// `RefreshCoordinator.setLocation`. Pro-only choices show a lock and open the paywall.
struct SettingsView: View {

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.openURL) private var openURL
    @Environment(RefreshCoordinator.self) private var coordinator
    @Environment(Store.self) private var store

    @State private var unit = SnapshotStore.shared.unit
    @State private var stored = SnapshotStore.shared.alertSettings
    @State private var place = SnapshotStore.shared.location?.placeName
    @State private var location = LocationService()
    @State private var sheet: SettingsSheet?
    @State private var managing = false
    @State private var locationNote: String?
    @State private var isLocating = false
    @State private var isSearching = false
    @State private var restoreNote: String?
    @State private var isRestoring = false

    private enum SettingsSheet: Identifiable {
        case paywall, legal(LegalDocument)
        var id: String {
            switch self {
            case .paywall: "paywall"
            case .legal(let document): document.rawValue
            }
        }
    }

    /// The settings as they apply to this user (free users see the free lead time and no summary).
    private var settings: AlertSettings { ProGate.clamp(stored, isPro: store.isPro) }

    /// The alerts switch as iOS allows it: never on while no notification can arrive.
    private var alertsStatus: AlertsStatus {
        AlertsStatus(enabled: settings.enabled, authorization: coordinator.alertAuthorization)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    unitSection
                    alertsSection
                    locationSection
                    subscriptionSection
                    aboutSection
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 32)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .accessibilityIdentifier("settingsScroll")
        }
        .background(Theme.background.ignoresSafeArea())
        .tint(Theme.accent)
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .paywall: PaywallView(source: "settings")
            case .legal(let document): LegalDocumentView(document: document, showsDone: true)
            }
        }
        .manageSubscriptionsSheet(isPresented: $managing)
        // The user may have changed notifications in the Settings app since the last read.
        .task { await coordinator.updateAlertAuthorization() }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Settings")
                .font(.title2.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("settingsTitle")
            Spacer(minLength: 12)
            Button(String(localized: "Done")) { dismiss() }
                .font(.body)
                .foregroundStyle(Theme.accent)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
                .buttonStyle(.plain)
        }
        .padding(.horizontal, 20)
        .padding(.top, 22)
        .padding(.bottom, 4)
    }

    // MARK: Units

    private var unitSection: some View {
        SettingsSection(String(localized: "Units"), id: "units") {
            SettingsPanel {
                chipRow {
                    ForEach(PressureUnit.allCases, id: \.self) { option in
                        SettingsChip(title: option.rawValue, selected: unit == option) { setUnit(option) }
                            .accessibilityLabel(TodayCopy.spokenName(option))
                            .accessibilityIdentifier("unit-\(option.rawValue)")
                    }
                }
                .padding(14)
            }
        }
    }

    // MARK: Alerts

    private var alertsSection: some View {
        SettingsSection(String(localized: "Alerts"), id: "alerts") {
            SettingsPanel {
                Toggle(isOn: Binding(get: { alertsStatus.switchIsOn }, set: setAlertsEnabled)) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Pressure change alerts")
                            .foregroundStyle(Theme.ink)
                        Text(store.isPro ? String(localized: "Moderate and high drops")
                                         : String(localized: "High drops. Moderate drops with Pro."))
                            .font(.footnote)
                            .foregroundStyle(Theme.secondaryInk)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .frame(minHeight: 54)
                .accessibilityIdentifier("alertsToggle")
                if let prompt = alertsStatus.prompt {
                    alertsPrompt(prompt)
                }
                SettingsDivider()
                leadTimeRow
                    .disabled(!settings.enabled)
                SettingsDivider()
                quietHoursRow
                    .disabled(!settings.enabled)
                SettingsDivider()
                morningSummaryRow
            }
        }
    }

    /// Why alerts can't arrive, and the one step that fixes it.
    @ViewBuilder
    private func alertsPrompt(_ prompt: AlertsStatus.Prompt) -> some View {
        if let message = prompt.message {
            note(message)
                .accessibilityIdentifier("alertsPermissionNote")
        }
        let blocked = alertsStatus == .blocked
        linkRow(prompt.action, symbol: blocked ? "gear" : "bell.badge", id: "alertsPermission") {
            if blocked { openNotificationSettings() } else { setAlertsEnabled(true) }
        }
    }

    private var leadTimeRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Heads-up before a drop")
                .foregroundStyle(Theme.ink)
                .accessibilityIdentifier("leadTimeTitle")
            chipRow {
                ForEach(ProGate.leadHourOptions, id: \.self) { hours in
                    let locked = ProGate.isLocked(leadHours: hours, isPro: store.isPro)
                    SettingsChip(title: SettingsCopy.leadName(hours), selected: settings.leadHours == hours,
                                 locked: locked) {
                        if locked { sheet = .paywall } else { save { $0.leadHours = hours } }
                    }
                    .accessibilityLabel(SettingsCopy.spokenLeadName(hours))
                    .accessibilityValue(locked ? String(localized: "Pro") : "")
                    .accessibilityHint(locked ? String(localized: "Opens Isobar Pro") : "")
                    .accessibilityIdentifier("lead-\(hours)")
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }

    private var quietHoursRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Quiet hours")
                .foregroundStyle(Theme.ink)
                .accessibilityIdentifier("quietTitle")
            Text("No alerts arrive between these times.")
                .font(.footnote)
                .foregroundStyle(Theme.secondaryInk)
                .accessibilityIdentifier("quietDetail")
            adaptiveStack {
                hourPicker(String(localized: "From"), \.quietStartHour, id: "quietStart")
                hourPicker(String(localized: "Until"), \.quietEndHour, id: "quietEnd")
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }

    private func hourPicker(_ title: String, _ field: WritableKeyPath<AlertSettings, Int> & Sendable,
                            id: String) -> some View {
        let hour = settings[keyPath: field]
        return Menu {
            Picker(title, selection: Binding(get: { hour }, set: { h in save { $0[keyPath: field] = h } })) {
                ForEach(0..<24, id: \.self) { Text(SettingsCopy.hourName($0)).tag($0) }
            }
        } label: {
            HStack(spacing: 6) {
                Text(title)
                    .foregroundStyle(Theme.secondaryInk)
                Text(SettingsCopy.hourName(hour))
                    .fontWeight(.semibold)
                    .foregroundStyle(Theme.ink)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryInk)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .background(Theme.background, in: .capsule)
            .contentShape(Capsule())
        }
        .accessibilityLabel(title)
        .accessibilityValue(SettingsCopy.hourName(hour))
        .accessibilityIdentifier(id)
    }

    @ViewBuilder
    private var morningSummaryRow: some View {
        if store.isPro {
            Menu {
                Picker(String(localized: "Morning summary"), selection: Binding(
                    get: { settings.morningSummaryHour },
                    set: { h in save { $0.morningSummaryHour = h } })) {
                    Text("Off").tag(Int?.none)
                    ForEach(SettingsCopy.summaryHours, id: \.self) { Text(SettingsCopy.hourName($0)).tag(Int?.some($0)) }
                }
            } label: {
                summaryLabel(value: settings.morningSummaryHour.map(SettingsCopy.hourName) ?? String(localized: "Off"),
                             locked: false)
            }
            .accessibilityIdentifier("morningSummary")
        } else {
            Button { sheet = .paywall } label: {
                summaryLabel(value: String(localized: "Pro"), locked: true)
            }
            .buttonStyle(.plain)
            .accessibilityHint(String(localized: "Opens Isobar Pro"))
            .accessibilityIdentifier("morningSummary")
        }
    }

    private func summaryLabel(value: String, locked: Bool) -> some View {
        adaptiveStack {
            VStack(alignment: .leading, spacing: 3) {
                Text("Morning summary")
                    .foregroundStyle(Theme.ink)
                Text("The day's pressure in one notification.")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryInk)
            }
            .frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? nil : .infinity, alignment: .leading)
            HStack(spacing: 6) {
                if locked {
                    Image(systemName: "lock.fill")
                        .font(.footnote)
                        .accessibilityHidden(true)
                }
                Text(value)
                    .fontWeight(.semibold)
            }
            .foregroundStyle(locked ? Theme.accent : Theme.ink)
        }
        .multilineTextAlignment(.leading)
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
        .contentShape(Rectangle())
    }

    // MARK: Location

    private var locationSection: some View {
        SettingsSection(String(localized: "Location"), id: "location") {
            VStack(alignment: .leading, spacing: 12) {
                SettingsPanel {
                    HStack(spacing: 12) {
                        Image(systemName: "mappin.and.ellipse")
                            .foregroundStyle(Theme.secondaryInk)
                            .accessibilityHidden(true)
                        Text(place ?? String(localized: "No location yet"))
                            .foregroundStyle(Theme.ink)
                        Spacer(minLength: 0)
                        if isLocating { ProgressView() }
                    }
                    .padding(.horizontal, 18)
                    .frame(minHeight: 54)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("placeName")
                }
                if let locationNote { note(locationNote) }
                adaptiveStack {
                    Button { Task { await useCurrentLocation() } } label: {
                        Label(String(localized: "Current location"), systemImage: "location.fill")
                    }
                    .buttonStyle(QuietButtonStyle())
                    .accessibilityIdentifier("currentLocation")
                    Button { isSearching.toggle() } label: {
                        Label(String(localized: "Search city"), systemImage: "magnifyingglass")
                    }
                    .buttonStyle(QuietButtonStyle())
                    .accessibilityIdentifier("searchCity")
                }
                .disabled(isLocating)
                if isSearching {
                    CitySearch(location: location) { name, cell in
                        Task { await choose(name: name, cell: cell) }
                    }
                }
            }
        }
    }

    // MARK: Subscription

    private var subscriptionSection: some View {
        SettingsSection(String(localized: "Isobar Pro"), id: "pro") {
            SettingsPanel {
                if store.isPro {
                    linkRow(String(localized: "Manage subscription"), symbol: "creditcard", id: "manageSubscription") {
                        managing = true
                    }
                } else {
                    linkRow(String(localized: "Get Isobar Pro"), symbol: "lock.open", id: "getPro") {
                        sheet = .paywall
                    }
                }
                SettingsDivider()
                linkRow(String(localized: "Restore purchases"), symbol: "arrow.clockwise", id: "restore",
                        busy: isRestoring) {
                    Task { await restore() }
                }
                .disabled(isRestoring)
                if let restoreNote { note(restoreNote) }
            }
        }
    }

    // MARK: About

    private var aboutSection: some View {
        SettingsSection(String(localized: "About"), id: "about") {
            VStack(alignment: .leading, spacing: 14) {
                SettingsPanel {
                    linkRow(LegalDocument.privacy.title, symbol: "hand.raised", id: "privacy") {
                        sheet = .legal(.privacy)
                    }
                    SettingsDivider()
                    linkRow(LegalDocument.terms.title, symbol: "doc.text", id: "terms") {
                        sheet = .legal(.terms)
                    }
                }
                Text(Disclaimer.text)
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("disclaimer")
                Text(SettingsCopy.version(
                    short: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
                    build: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String))
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryInk)
                    .accessibilityIdentifier("version")
            }
        }
    }

    // MARK: Pieces

    private func linkRow(_ title: String, symbol: String, id: String, busy: Bool = false,
                         action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .foregroundStyle(Theme.secondaryInk)
                    .frame(width: 24)
                    .accessibilityHidden(true)
                Text(title)
                    .foregroundStyle(Theme.ink)
                Spacer(minLength: 0)
                if busy {
                    ProgressView()
                } else {
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.secondaryInk)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .frame(minHeight: 54)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(Theme.ink)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 18)
            .padding(.bottom, 12)
    }

    /// Side by side while it fits; stacked at accessibility sizes.
    private func adaptiveStack(@ViewBuilder content: () -> some View) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 10))
        return layout(content)
    }

    private func chipRow(@ViewBuilder content: () -> some View) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))
        return layout(content)
    }

    // MARK: Actions

    /// Stores the change, then recomputes and replans from stored samples (never a fetch).
    private func save(_ change: (inout AlertSettings) -> Void) {
        stored = SnapshotStore.shared.update { fields in
            change(&fields.alertSettings)
            return fields.alertSettings
        }
        Task { await coordinator.refresh(reason: .recompute) }
    }

    private func setUnit(_ option: PressureUnit) {
        unit = option
        SnapshotStore.shared.update { $0.unit = option }
        Task { await coordinator.refresh(reason: .recompute) }
    }

    /// Turning alerts on asks for permission; once refused, only the Settings app can allow
    /// it, so it opens there. A refusal shows through `alertsStatus`.
    private func setAlertsEnabled(_ enabled: Bool) {
        save { $0.enabled = enabled }
        guard enabled else { return }
        if alertsStatus == .blocked {
            openNotificationSettings()
        } else {
            Task { await coordinator.requestAlertPermission() }
        }
    }

    private func openNotificationSettings() {
        guard let url = URL(string: UIApplication.openNotificationSettingsURLString) else { return }
        openURL(url)
    }

    private func useCurrentLocation() async {
        locationNote = nil
        guard await location.authorize() else {
            locationNote = String(localized: "Location is off for Isobar. Search for a city, or turn it on in the Settings app.")
            return
        }
        isLocating = true
        defer { isLocating = false }
        guard let (cell, name) = await location.currentCell() else {
            locationNote = String(localized: "Couldn't find your location. Search for a city instead.")
            return
        }
        await coordinator.setLocation(cell: cell, placeName: name, isManual: false)
        place = name
    }

    private func choose(name: String, cell: LocationCell) async {
        isSearching = false
        isLocating = true
        defer { isLocating = false }
        await coordinator.setLocation(cell: cell, placeName: name, isManual: true)
        place = name
    }

    private func restore() async {
        restoreNote = nil
        isRestoring = true
        defer { isRestoring = false }
        do {
            try await store.restore()
        } catch StoreKitError.userCancelled {
            return
        } catch {
            restoreNote = String(localized: "Couldn't restore purchases: \(error.localizedDescription)")
            return
        }
        restoreNote = store.isPro ? String(localized: "Isobar Pro is active.")
                                  : String(localized: "No Isobar Pro subscription was found for this Apple Account.")
    }
}
