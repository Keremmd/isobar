import XCTest
import StoreKit
import StoreKitTest
@testable import Isobar

/// Every StoreKit call here runs against `Isobar.storekit` through an attached test session,
/// under a hard time limit: never against the real App Store, never long enough to hang the suite.
@MainActor
final class StoreTests: XCTestCase {
    private var session: SKTestSession?
    private var snapshots: SnapshotStore!
    private var dir: URL!

    override func setUp() async throws {
        executionTimeAllowance = 60
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        snapshots = SnapshotStore(directory: dir)
        session = try await StoreKitTestSupport.attachedSession()
    }

    override func tearDown() async throws {
        if let session {
            try await session.setSimulatedError(nil, forAPI: .purchase)
            try await session.setSimulatedError(nil, forAPI: .verification)
            try await session.setSimulatedError(nil, forAPI: .appStoreSync)
        }
        try? FileManager.default.removeItem(at: dir)
    }

    private var attached: SKTestSession {
        get throws { try XCTUnwrap(session, "setUp attaches a StoreKit test session") }
    }

    private func load(_ store: Store) async throws {
        try await StoreKitTestSupport.withTimeout(.seconds(10), "Store.load()") { await store.load() }
    }

    private func purchase(_ product: Product, with store: Store) async throws -> Store.PurchaseOutcome {
        try await StoreKitTestSupport.purchase(product, with: store)
    }

    private func refreshEntitlements(_ store: Store) async throws {
        try await StoreKitTestSupport.withTimeout(.seconds(5), "Store.updateEntitlements()") { await store.updateEntitlements() }
    }

    func testProductsLoadFromConfig() async throws {
        let store = Store(snapshots: snapshots)
        try await load(store)
        XCTAssertEqual(store.products.count, 2)
        XCTAssertEqual(store.products.first { $0.id == "com.isobar.app.pro.yearly" }?.displayPrice, "$19.99")
        XCTAssertEqual(store.isEligibleForTrial, true)
        XCTAssertFalse(store.loadFailed)
    }

    func testTrialEligibilityIsUnknownUntilLoadedThenRechecked() async throws {
        let store = Store(snapshots: snapshots)
        XCTAssertNil(store.isEligibleForTrial, "unknown before the App Store answers")
        try await load(store)
        XCTAssertEqual(store.isEligibleForTrial, true)
        let yearly = try XCTUnwrap(store.products.first { $0.id == "com.isobar.app.pro.yearly" })
        _ = try await purchase(yearly, with: store)
        try await StoreKitTestSupport.withTimeout(.seconds(10), "refreshTrialEligibility") {
            await store.refreshTrialEligibility()
        }
        XCTAssertEqual(store.isEligibleForTrial, false, "the trial was used")
    }

    func testFailedPurchaseThrowsForThePaywallToShow() async throws {
        let store = Store(snapshots: snapshots)
        try await load(store)
        let monthly = try XCTUnwrap(store.products.first { $0.id == "com.isobar.app.pro.monthly" })
        try await attached.setSimulatedError(.generic(.networkError(URLError(.notConnectedToInternet))), forAPI: .purchase)
        do {
            _ = try await purchase(monthly, with: store)
            XCTFail("a failed purchase throws")
        } catch let error as StoreKitTestSupport.PurchasesRoutedToSandbox {
            XCTFail(error.localizedDescription)
        } catch {}
        XCTAssertFalse(store.isPro)
    }

    func testUnverifiedPurchaseThrowsAndDoesNotUnlock() async throws {
        let store = Store(snapshots: snapshots)
        try await load(store)
        let monthly = try XCTUnwrap(store.products.first { $0.id == "com.isobar.app.pro.monthly" })
        try await attached.setSimulatedError(.verification(.invalidSignature), forAPI: .verification)
        do {
            _ = try await purchase(monthly, with: store)
            XCTFail("an unverified purchase throws")
        } catch let error as Store.PurchaseError {
            XCTAssertEqual(error, .unverified)
        }
        XCTAssertFalse(store.isPro)
    }

    func testFailedRestoreThrows() async throws {
        let store = Store(snapshots: snapshots)
        try await load(store)
        try await attached.setSimulatedError(.generic(.networkError(URLError(.notConnectedToInternet))), forAPI: .appStoreSync)
        do {
            // A loaded session is guaranteed by setUp; the limit is the backstop against a sync
            // that reaches the real App Store and waits for a sign-in.
            try await StoreKitTestSupport.withTimeout(.seconds(15), "Store.restore()") { try await store.restore() }
            XCTFail("a failed restore throws")
        } catch is StoreKitTestSupport.TimedOut {
            XCTFail("Restore hung instead of failing with the simulated error")
        } catch {}
        XCTAssertFalse(store.isPro)
    }

    func testPurchaseUnlocksPro() async throws {
        let store = Store(snapshots: snapshots)
        var changes = 0
        store.onProChanged = { changes += 1 }
        try await load(store)
        let yearly = try XCTUnwrap(store.products.first { $0.id == "com.isobar.app.pro.yearly" })
        let outcome = try await purchase(yearly, with: store)
        XCTAssertEqual(outcome, .purchased)
        XCTAssertTrue(store.isPro)
        XCTAssertTrue(snapshots.isPro)
        XCTAssertEqual(changes, 1)
    }

    func testExpiryLocksPro() async throws {
        let store = Store(snapshots: snapshots)
        try await load(store)
        let yearly = try XCTUnwrap(store.products.first { $0.id == "com.isobar.app.pro.yearly" })
        _ = try await purchase(yearly, with: store)
        XCTAssertTrue(store.isPro)
        // A cancelled (non-renewing) subscription that then expires.
        for t in try attached.allTransactions() { try attached.disableAutoRenewForTransaction(identifier: t.identifier) }
        try attached.expireSubscription(productIdentifier: "com.isobar.app.pro.yearly")
        for _ in 0..<20 {
            try await refreshEntitlements(store)
            if !store.isPro { break }
            try await Task.sleep(for: .milliseconds(200))
        }
        XCTAssertFalse(store.isPro)
        XCTAssertFalse(snapshots.isPro)
    }

    func testRefundLocksPro() async throws {
        let store = Store(snapshots: snapshots)
        try await load(store)
        let yearly = try XCTUnwrap(store.products.first { $0.id == "com.isobar.app.pro.yearly" })
        _ = try await purchase(yearly, with: store)
        XCTAssertTrue(store.isPro)
        for t in try attached.allTransactions() { try attached.refundTransaction(identifier: t.identifier) }
        for _ in 0..<20 {
            try await refreshEntitlements(store)
            if !store.isPro { break }
            try await Task.sleep(for: .milliseconds(200))
        }
        XCTAssertFalse(store.isPro)
        XCTAssertFalse(snapshots.isPro)
    }

    func testLaunchRestoresPro() async throws {
        let first = Store(snapshots: snapshots)
        try await load(first)
        let yearly = try XCTUnwrap(first.products.first { $0.id == "com.isobar.app.pro.yearly" })
        _ = try await purchase(yearly, with: first)
        // Fresh launch: empty snapshot, existing entitlement.
        let freshDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: freshDir) }
        let fresh = SnapshotStore(directory: freshDir)
        let relaunched = Store(snapshots: fresh)
        XCTAssertFalse(relaunched.isPro)
        try await load(relaunched)
        XCTAssertTrue(relaunched.isPro)
        XCTAssertTrue(fresh.isPro)
    }
}

@MainActor
final class SensorConversionTests: XCTestCase {
    func testKPaConvertsToHPa() {
        XCTAssertEqual(SensorService.hPa(fromKPa: 101.325), 1013.25, accuracy: 0.0001)
    }
}
