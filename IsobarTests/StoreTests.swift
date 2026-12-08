import XCTest
import StoreKitTest
@testable import Isobar

@MainActor
final class StoreTests: XCTestCase {
    private var session: SKTestSession!
    private var snapshots: SnapshotStore!
    private var dir: URL!

    override func setUp() async throws {
        session = try SKTestSession(configurationFileNamed: "Isobar")
        session.resetToDefaultState()
        session.disableDialogs = true
        session.clearTransactions()
        try await Task.sleep(for: .milliseconds(300))
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        snapshots = SnapshotStore(directory: dir)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: dir)
    }

    func testProductsLoadFromConfig() async throws {
        let store = Store(snapshots: snapshots)
        await store.load()
        XCTAssertEqual(store.products.count, 2)
        XCTAssertEqual(store.products.first { $0.id == "com.isobar.app.pro.yearly" }?.displayPrice, "$19.99")
        XCTAssertTrue(store.isEligibleForTrial)
    }

    func testPurchaseUnlocksPro() async throws {
        let store = Store(snapshots: snapshots)
        var changes = 0
        store.onProChanged = { changes += 1 }
        await store.load()
        let yearly = try XCTUnwrap(store.products.first { $0.id == "com.isobar.app.pro.yearly" })
        let ok = try await store.purchase(yearly)
        XCTAssertTrue(ok)
        XCTAssertTrue(store.isPro)
        XCTAssertTrue(snapshots.isPro)
        XCTAssertEqual(changes, 1)
    }

    func testExpiryLocksPro() async throws {
        let store = Store(snapshots: snapshots)
        await store.load()
        let yearly = try XCTUnwrap(store.products.first { $0.id == "com.isobar.app.pro.yearly" })
        _ = try await store.purchase(yearly)
        XCTAssertTrue(store.isPro)
        // A cancelled (non-renewing) subscription that then expires.
        for t in session.allTransactions() { try session.disableAutoRenewForTransaction(identifier: t.identifier) }
        try session.expireSubscription(productIdentifier: "com.isobar.app.pro.yearly")
        for _ in 0..<20 {
            await store.updateEntitlements()
            if !store.isPro { break }
            try await Task.sleep(for: .milliseconds(200))
        }
        XCTAssertFalse(store.isPro)
        XCTAssertFalse(snapshots.isPro)
    }

    func testKPaConvertsToHPa() {
        XCTAssertEqual(SensorService.hPa(fromKPa: 101.325), 1013.25, accuracy: 0.0001)
    }
}
