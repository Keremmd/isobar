import SwiftUI
import SwiftData

@main
struct IsobarApp: App {
    private let container: ModelContainer

    init() {
        do {
            container = try SharedModelContainer.make()
        } catch {
            fatalError("Could not create model container: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            Text("Isobar")
                .font(.largeTitle.bold())
        }
        .modelContainer(container)
    }
}
