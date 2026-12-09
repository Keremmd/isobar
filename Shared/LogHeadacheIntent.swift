import AppIntents
import SwiftData

/// Logs a moderate headache right now, without opening the app. Used by the widget and the
/// Control Center control, so it only touches types the widget target compiles. It fetches
/// nothing: the app's next refresh other than a recompute (on foreground, in the background or
/// on a pull) backfills pressure around the entry when its hour has no stored sample.
struct LogHeadacheIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Headache"
    static let description = IntentDescription("Adds a moderate headache at the current time to your Isobar log.")
    static let openAppWhenRun = false

    /// Where the entry goes. Tests point this at an in-memory container.
    nonisolated(unsafe) static var containerProvider: () throws -> ModelContainer = {
        try SharedModelContainer.make()
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        // Keep the container alive for as long as its context is used: SwiftData traps if it
        // goes first, and in the widget process nothing else holds it.
        let container = try Self.containerProvider()
        try withExtendedLifetime(container) {
            let context = container.mainContext
            context.insert(HeadacheEntry(date: Date(), severity: 2, cell: SnapshotStore.shared.location?.cell))
            try context.save()
        }
        return .result()
    }
}
