import XCTest
import SwiftData
@testable import Isobar

@MainActor
final class HeadacheWriterTests: XCTestCase {
    private struct Boom: Error {}
    /// Held for the whole test: a ModelContext traps once its container is deallocated.
    private var container: ModelContainer!
    private var context: ModelContext!

    override func setUp() async throws {
        container = try SharedModelContainer.make(inMemory: true)
        context = container.mainContext
    }

    private func count() throws -> Int { try context.fetch(FetchDescriptor<HeadacheEntry>()).count }

    func testSavePersistsTheEntry() throws {
        try HeadacheWriter.save(HeadacheEntry(date: Date(), severity: 2), in: context)
        XCTAssertEqual(try count(), 1)
    }

    func testFailedSaveThrowsAndLeavesNothingBehind() throws {
        XCTAssertThrowsError(try HeadacheWriter.save(HeadacheEntry(date: Date(), severity: 2), in: context,
                                                     commit: { _ in throw Boom() })) { XCTAssertTrue($0 is Boom) }
        XCTAssertEqual(try count(), 0, "the failed entry is rolled back")
    }

    func testDeleteRemovesTheEntry() throws {
        let entry = HeadacheEntry(date: Date(), severity: 2)
        try HeadacheWriter.save(entry, in: context)
        try HeadacheWriter.delete(entry, in: context)
        XCTAssertEqual(try count(), 0)
    }

    func testFailedDeleteThrowsAndKeepsTheEntry() throws {
        let entry = HeadacheEntry(date: Date(), severity: 2)
        try HeadacheWriter.save(entry, in: context)
        XCTAssertThrowsError(try HeadacheWriter.delete(entry, in: context, commit: { _ in throw Boom() }))
        XCTAssertEqual(try count(), 1, "the delete is rolled back")
    }
}
