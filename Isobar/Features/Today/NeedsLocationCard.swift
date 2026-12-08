import SwiftUI
import IsobarCore

/// Asks for a location: the current one (with permission) or a searched city. Both go
/// through `RefreshCoordinator.setLocation`, which backfills history and refreshes.
struct NeedsLocationCard: View {
    @Environment(RefreshCoordinator.self) private var coordinator
    @State private var location = LocationService()
    @State private var waitingForPermission = false
    @State private var isWorking = false
    @State private var problem: String?
    @State private var isSearching = false
    @State private var query = ""
    @State private var results: [Place] = []
    @FocusState private var searchFocused: Bool

    private struct Place: Identifiable {
        let name: String
        let cell: LocationCell
        var id: String { "\(name)|\(cell.latitude),\(cell.longitude)" }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Image(systemName: "location.circle")
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(Theme.accent)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 8) {
                Text("Where should Isobar watch the pressure?")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                Text("Isobar reads the 48-hour pressure forecast for one place. Your location stays on your iPhone.")
                    .font(.body)
                    .foregroundStyle(Theme.secondaryInk)
            }
            .fixedSize(horizontal: false, vertical: true)

            if let problem {
                Text(problem)
                    .font(.footnote)
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: 12) {
                Button {
                    Task { await useCurrentLocation() }
                } label: {
                    Label("Allow location", systemImage: "location.fill")
                }
                .buttonStyle(PrimaryButtonStyle())

                if isSearching {
                    searchField
                } else {
                    Button {
                        isSearching = true
                        searchFocused = true
                    } label: {
                        Label("Search city", systemImage: "magnifyingglass")
                    }
                    .buttonStyle(QuietButtonStyle())
                }
            }
            .disabled(isWorking)

            if isWorking {
                ProgressView()
                    .frame(maxWidth: .infinity)
            }

            if isSearching, !results.isEmpty {
                resultList
            }
        }
        .onChange(of: location.authorization) {
            guard waitingForPermission else { return }
            waitingForPermission = false
            Task { await useCurrentLocation() }
        }
        .task(id: query) {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            let found = await location.search(query)
            guard !Task.isCancelled else { return }
            results = found.map { Place(name: $0.name, cell: $0.cell) }
        }
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Theme.secondaryInk)
            TextField("City", text: $query)
                .focused($searchFocused)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .foregroundStyle(Theme.ink)
        }
        .font(.body)
        .padding(.horizontal, 18)
        .frame(minHeight: 54)
        .background(Theme.surface, in: .capsule)
        .overlay(Capsule().strokeBorder(Theme.hairline, lineWidth: 1))
    }

    private var resultList: some View {
        VStack(spacing: 0) {
            ForEach(results.prefix(6)) { place in
                Button {
                    Task { await choose(place) }
                } label: {
                    HStack {
                        Text(place.name)
                            .foregroundStyle(Theme.ink)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.secondaryInk)
                    }
                    .padding(.vertical, 14)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if place.id != results.prefix(6).last?.id {
                    Divider().overlay(Theme.hairline)
                }
            }
        }
        .padding(.horizontal, 18)
        .background(Theme.surface, in: .rect(cornerRadius: 20))
    }

    // MARK: Actions

    private func useCurrentLocation() async {
        problem = nil
        switch location.authorization {
        case .notDetermined:
            waitingForPermission = true
            location.requestWhenInUse()
            return
        case .denied, .restricted:
            problem = String(localized: "Location is off for Isobar. Search for a city, or turn it on in Settings.")
            return
        default:
            break
        }
        isWorking = true
        defer { isWorking = false }
        guard let (cell, name) = await location.currentCell() else {
            problem = String(localized: "Couldn't find your location. Search for a city instead.")
            return
        }
        await coordinator.setLocation(cell: cell, placeName: name, isManual: false)
    }

    private func choose(_ place: Place) async {
        searchFocused = false
        isWorking = true
        defer { isWorking = false }
        await coordinator.setLocation(cell: place.cell, placeName: place.name, isManual: true)
    }
}
