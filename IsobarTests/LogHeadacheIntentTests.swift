import XCTest
import SwiftData
import IsobarCore
@testable import Isobar

@MainActor
final class LogHeadacheIntentTests: XCTestCase {
    private var container: ModelContainer!
    private var originalProvider: (() throws -> ModelContainer)!

    override func setUp() async throws {
        container = try SharedModelContainer.make(inMemory: true)
        originalProvider = LogHeadacheIntent.containerProvider
        let container = self.container!
        LogHeadacheIntent.containerProvider = { container }
    }

    override func tearDown() async throws {
        LogHeadacheIntent.containerProvider = originalProvider
    }

    func testIntentInsertsEntry() async throws {
        let before = Date()
        _ = try await LogHeadacheIntent().perform()
        let entries = try container.mainContext.fetch(FetchDescriptor<HeadacheEntry>())
        XCTAssertEqual(entries.count, 1)
        let entry = try XCTUnwrap(entries.first)
        XCTAssertEqual(entry.severity, 2)
        XCTAssertGreaterThanOrEqual(entry.date, before)
        XCTAssertLessThanOrEqual(entry.date, Date())
        XCTAssertNil(entry.kind)
    }

    func testIntentMetadata() {
        XCTAssertEqual(String(localized: LogHeadacheIntent.title), "Log Headache")
        XCTAssertFalse(LogHeadacheIntent.openAppWhenRun)
    }
}
