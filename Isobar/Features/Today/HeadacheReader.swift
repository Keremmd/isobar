import SwiftUI
import SwiftData

/// Owns the headache `@Query` so its parent can re-key it (`.id`) and force a fresh fetch.
/// The widget's Log button and the Control Center control save entries from another process;
/// a resident app's `@Query` is not told about those rows, a new query fetches them from the store.
struct HeadacheReader<Content: View>: View {
    @Query(sort: \HeadacheEntry.date) private var headaches: [HeadacheEntry]
    @ViewBuilder let content: ([HeadacheEntry]) -> Content

    var body: some View {
        content(headaches)
    }
}

/// A counter that moves each time the scene becomes active, used as the `HeadacheReader`'s id.
struct QueryGeneration: Equatable {
    private(set) var value = 0

    mutating func scenePhaseChanged(from old: ScenePhase, to new: ScenePhase) {
        if new == .active, old != .active { value += 1 }
    }
}
