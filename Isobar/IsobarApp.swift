import SwiftUI
import SwiftData
import BackgroundTasks
import os

@main
struct IsobarApp: App {
    nonisolated static let refreshTaskID = "com.isobar.app.refresh"
    nonisolated private static let refreshInterval: TimeInterval = 6 * 3600

    nonisolated private static let log = Logger(subsystem: "com.isobar.app", category: "background")
    private let container: ModelContainer
    @State private var coordinator: RefreshCoordinator
    @State private var store = Store()
    @State private var sensor = IsobarApp.makeSensor()
    /// Follows the user on every foreground (spec §3); never asks for permission itself.
    @State private var location = LocationService()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let container: ModelContainer
        do {
            container = try SharedModelContainer.make()
        } catch {
            fatalError("Could not create model container: \(error)")
        }
        #if DEBUG
        if DebugLaunch.disablesAnimations { UIView.setAnimationsEnabled(false) }
        DebugLaunch.applyOnboardingOverride()
        if DebugLaunch.now != nil { DebugLaunch.clearForPinnedClock(store: .shared, context: container.mainContext) }
        #endif
        self.container = container
        let coordinator = RefreshCoordinator.live(modelContainer: container)
        _coordinator = State(initialValue: coordinator)
        Self.registerBackgroundRefresh(coordinator)
    }

    var body: some Scene {
        WindowGroup {
            root
                .environment(coordinator)
                .environment(store)
                .environment(sensor)
                .task {
                    #if DEBUG
                    if let seed = DebugLaunch.seedLocation, SnapshotStore.shared.location?.cell != seed.cell {
                        await coordinator.setLocation(cell: seed.cell, placeName: seed.placeName, isManual: seed.isManual)
                    }
                    if let count = DebugLaunch.seedHeadaches {
                        DebugLaunch.seedHeadaches(count, context: container.mainContext, now: DebugLaunch.now ?? Date())
                        await coordinator.refresh(reason: .userPull)
                    }
                    if DebugLaunch.skipsStoreKitAtLaunch { return }
                    #endif
                    store.onProChanged = { [coordinator] in await coordinator.proChanged() }
                    let listener = store.listenForTransactions()
                    await store.load()
                    // Keep the listener alive for as long as this view task lives.
                    await withTaskCancellationHandler { await listener.value } onCancel: { listener.cancel() }
                }
        }
        .modelContainer(container)
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                Task { await coordinator.updateAlertAuthorization() }
                Task { await coordinator.foregroundRefresh(location: location) }
            case .background:
                Self.scheduleBackgroundRefresh()
            default:
                break
            }
        }
    }

    @ViewBuilder
    private var root: some View {
        #if DEBUG
        if let mode = DebugLaunch.widgetGallery {
            WidgetGallery(mode: mode)
        } else {
            TodayView()
        }
        #else
        TodayView()
        #endif
    }

    private static func makeSensor() -> SensorService {
        #if DEBUG
        if let hPa = DebugLaunch.mockSensorHPa { return .fixed(hPa: hPa) }
        #endif
        return SensorService()
    }

    /// BGTaskScheduler calls these handlers on a background queue, so they must not inherit
    /// the App's main-actor isolation; the refresh itself hops to the main actor explicitly.
    nonisolated private static func registerBackgroundRefresh(_ coordinator: RefreshCoordinator) {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: refreshTaskID, using: nil) { @Sendable task in
            scheduleBackgroundRefresh()
            let completion = OneShotCompletion(task)
            let work = Task { @MainActor in
                IsobarApp.log.info("Background refresh started")
                await coordinator.refresh(reason: .background)
                IsobarApp.log.info("Background refresh finished")
                completion.complete(success: !Task.isCancelled)
            }
            task.expirationHandler = { @Sendable in
                work.cancel()
                completion.complete(success: false)
            }
        }
    }

    nonisolated private static func scheduleBackgroundRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: refreshTaskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: refreshInterval)
        try? BGTaskScheduler.shared.submit(request)
    }
}

/// Calls `setTaskCompleted` exactly once, whichever of the work or the expiration gets there first.
private final class OneShotCompletion: @unchecked Sendable {
    private let task: BGTask
    private let lock = NSLock()
    private var done = false

    init(_ task: BGTask) { self.task = task }

    func complete(success: Bool) {
        lock.lock()
        let first = !done
        done = true
        lock.unlock()
        if first { task.setTaskCompleted(success: success) }
    }
}
