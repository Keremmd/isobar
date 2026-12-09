import XCTest
import SwiftUI
@testable import Isobar

final class QueryGenerationTests: XCTestCase {
    func testMovesEachTimeTheSceneBecomesActive() {
        var generation = QueryGeneration()
        generation.scenePhaseChanged(from: .inactive, to: .active)
        XCTAssertEqual(generation.value, 1, "launch")
        generation.scenePhaseChanged(from: .active, to: .inactive)
        generation.scenePhaseChanged(from: .inactive, to: .background)
        XCTAssertEqual(generation.value, 1, "leaving the foreground does not refetch")
        generation.scenePhaseChanged(from: .background, to: .inactive)
        generation.scenePhaseChanged(from: .inactive, to: .active)
        XCTAssertEqual(generation.value, 2, "back from the widget or Control Center: refetch")
        generation.scenePhaseChanged(from: .active, to: .active)
        XCTAssertEqual(generation.value, 2)
    }
}
