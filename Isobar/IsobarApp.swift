import SwiftUI
import SwiftData
import BackgroundTasks

@main
struct IsobarApp: App {
    static let refreshTaskID = "com.isobar.app.refresh"
    private static let refreshInterval: TimeInterval = 6 * 3600

    private let container: ModelContainer
    @State private var coordinator: RefreshCoordinator
    @State private var store = Store()
    @State private var sensor = SensorService()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let container: ModelContainer
        do {
            container = try SharedModelContainer.make()
        } catch {
            fatalError("Could not create model container: \(error)")
        }
        self.container = container
        let coordinator = RefreshCoordinator.live(modelContainer: container)
        _coordinator = State(initialValue: coordinator)
        Self.registerBackgroundRefresh(coordinator)
    }

    var body: some Scene {
        WindowGroup {
            Text("Isobar")
                .font(.largeTitle.bold())
                .environment(coordinator)
                .environment(store)
                .environment(sensor)
                .task {
                    store.onProChanged = { [coordinator] in await coordinator.refresh(reason: .userPull) }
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
                Task { await coordinator.refresh(reason: .foreground) }
            case .background:
                Self.scheduleBackgroundRefresh()
            default:
                break
            }
        }
    }

    private static func registerBackgroundRefresh(_ coordinator: RefreshCoordinator) {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: refreshTaskID, using: nil) { task in
            scheduleBackgroundRefresh()
            let completion = OneShotCompletion(task)
            let work = Task { @MainActor in
                await coordinator.refresh(reason: .background)
                completion.complete(success: !Task.isCancelled)
            }
            task.expirationHandler = {
                work.cancel()
                completion.complete(success: false)
            }
        }
    }

    private static func scheduleBackgroundRefresh() {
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
