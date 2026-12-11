import SwiftUI
import IsobarCore

/// Asks for a location: the current one (with permission) or a searched city. Both go
/// through `RefreshCoordinator.setLocation`, which backfills history and refreshes.
struct NeedsLocationCard: View {
    @Environment(RefreshCoordinator.self) private var coordinator
    @State private var location = LocationService()
    @State private var isWorking = false
    @State private var problem: String?
    @State private var isSearching = false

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
                    CitySearch(location: location) { name, cell in
                        Task { await choose(name: name, cell: cell) }
                    }
                } else {
                    Button {
                        isSearching = true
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
        }
    }

    // MARK: Actions

    private func useCurrentLocation() async {
        problem = nil
        guard await location.authorize() else {
            problem = String(localized: "Location is off for Isobar. Search for a city, or turn it on in Settings.")
            return
        }
        isWorking = true
        defer { isWorking = false }
        guard let (cell, name) = await location.currentCell() else {
            problem = String(localized: "Couldn't find your location. Search for a city instead.")
            return
        }
        await coordinator.setLocation(cell: cell, placeName: name, isManual: false)
    }

    private func choose(name: String, cell: LocationCell) async {
        isWorking = true
        defer { isWorking = false }
        await coordinator.setLocation(cell: cell, placeName: name, isManual: true)
    }
}
