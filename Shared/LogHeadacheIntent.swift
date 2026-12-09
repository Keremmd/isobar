import AppIntents
import SwiftData

/// Logs a moderate headache right now, without opening the app. Used by the widget and the
/// Control Center control, so it only touches types the widget target compiles; the app
/// refreshes and backfills the entry the next time it runs.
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
        let context = try Self.containerProvider().mainContext
        context.insert(HeadacheEntry(date: Date(), severity: 2, cell: SnapshotStore.shared.location?.cell))
        try context.save()
        return .result()
    }
}
