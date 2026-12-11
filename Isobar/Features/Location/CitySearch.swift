import SwiftUI
import IsobarCore

/// A city field and its matches. Picking one calls `onChoose`; the caller stores it through
/// `RefreshCoordinator.setLocation(isManual: true)`.
struct CitySearch: View {
    let location: LocationService
    let onChoose: (_ name: String, _ cell: LocationCell) -> Void

    @State private var query = ""
    @State private var results: [Place] = []
    @FocusState private var focused: Bool

    private struct Place: Identifiable {
        let name: String
        let cell: LocationCell
        var id: String { "\(name)|\(cell.latitude),\(cell.longitude)" }
    }

    var body: some View {
        VStack(spacing: 12) {
            field
            if !results.isEmpty { resultList }
        }
        .task { focused = true }
        .task(id: query) {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            let found = await location.search(query)
            guard !Task.isCancelled else { return }
            results = found.map { Place(name: $0.name, cell: $0.cell) }
        }
    }

    private var field: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Theme.secondaryInk)
                .accessibilityHidden(true)
            TextField(String(localized: "City"), text: $query)
                .focused($focused)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .foregroundStyle(Theme.ink)
                .accessibilityIdentifier("citySearchField")
        }
        .font(.body)
        .padding(.horizontal, 18)
        .frame(minHeight: 54)
        .background(Theme.surface, in: .capsule)
        .overlay(Capsule().strokeBorder(Theme.hairline, lineWidth: 1))
    }

    private var resultList: some View {
        let shown = Array(results.prefix(6))
        return VStack(spacing: 0) {
            ForEach(shown) { place in
                Button {
                    focused = false
                    onChoose(place.name, place.cell)
                } label: {
                    HStack {
                        Text(place.name)
                            .foregroundStyle(Theme.ink)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.secondaryInk)
                            .accessibilityHidden(true)
                    }
                    .padding(.vertical, 14)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if place.id != shown.last?.id {
                    Divider().overlay(Theme.hairline)
                }
            }
        }
        .padding(.horizontal, 18)
        .background(Theme.surface, in: .rect(cornerRadius: 20))
    }
}
