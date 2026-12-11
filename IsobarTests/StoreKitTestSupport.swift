import XCTest
import StoreKit
import StoreKitTest
@testable import Isobar

/// StoreKit tests must never reach the real App Store: without an attached test session,
/// `AppStore.sync()` waits for a sign-in that never comes and the suite hangs. Every StoreKit
/// test starts from `attachedSession()`, and every StoreKit await goes through `withTimeout`.
enum StoreKitTestSupport {
    struct NotAttached: LocalizedError, CustomStringConvertible {
        var description: String { errorDescription ?? "NotAttached" }
        let attempts: Int
        var errorDescription: String? {
            "The StoreKit test session never attached: Isobar.storekit's products did not load after "
                + "\(attempts) attempts in 10 s. Not calling purchase or AppStore.sync() without it."
        }
    }

    /// storekitd fixes a process's purchase environment when the process first reaches it. The
    /// first host launch after a fresh install gets there before SKTestSession has saved
    /// Isobar.storekit, so its purchases go to the App Store sandbox and wait for a sign-in, even
    /// though products and restores come from the configuration. Nothing in-process can undo that;
    /// a second run (a new host process) is routed to the configuration.
    struct PurchasesRoutedToSandbox: LocalizedError, CustomStringConvertible {
        var description: String { errorDescription ?? "PurchasesRoutedToSandbox" }
        var errorDescription: String? {
            "This test host's StoreKit purchases go to the App Store sandbox, not Isobar.storekit "
                + "(first host launch after a fresh install). Run the tests again."
        }
    }

    @MainActor private static var updatesListener: Task<Void, Never>?

    /// Set once a purchase in this process has timed out; later StoreKit tests fail at once.
    @MainActor static var purchasesRoutedToSandbox = false

    /// A purchase under a hard limit. A timeout marks the process as routed to the sandbox.
    @MainActor
    static func purchase(_ product: Product, with store: Store) async throws -> Store.PurchaseOutcome {
        do {
            return try await withTimeout(.seconds(15), "Store.purchase") { try await store.purchase(product) }
        } catch is TimedOut {
            purchasesRoutedToSandbox = true
            throw PurchasesRoutedToSandbox()
        }
    }

    struct TimedOut: LocalizedError, CustomStringConvertible {
        var description: String { errorDescription ?? "TimedOut" }
        let what: String
        var errorDescription: String? { "\(what) did not finish in time; StoreKit may be talking to the real App Store." }
    }

    /// A reset, dialog-free, trial-eligible session whose products load. Recreates the session
    /// until both products load, for at most `limit`; otherwise throws `NotAttached`.
    @MainActor
    static func attachedSession(limit: Duration = .seconds(10)) async throws -> SKTestSession {
        if purchasesRoutedToSandbox { throw PurchasesRoutedToSandbox() }
        // The app listens for transaction updates at launch, but not while it hosts unit tests.
        if updatesListener == nil { updatesListener = Task { for await _ in Transaction.updates {} } }
        let clock = ContinuousClock()
        let deadline = clock.now + limit
        var attempts = 0
        while true {
            attempts += 1
            let session = try SKTestSession(configurationFileNamed: "Isobar")
            session.resetToDefaultState()
            session.disableDialogs = true
            session.clearTransactions()
            try await Task.sleep(for: .milliseconds(300))
            let loaded = (try? await withTimeout(.seconds(3), "Loading products") {
                try await Product.products(for: Store.productIDs).count
            }) ?? 0
            if loaded == Store.productIDs.count {
                if attempts > 1 { print("StoreKit test session attached on attempt \(attempts)") }
                return session
            }
            print("StoreKit test session not attached (attempt \(attempts), \(loaded) products)")
            guard clock.now < deadline else { throw NotAttached(attempts: attempts) }
            try await Task.sleep(for: .seconds(1))
        }
    }

    /// Runs `operation` and returns its result, or throws `TimedOut` after `limit` without
    /// waiting for it: StoreKit calls don't always honour cancellation.
    @MainActor
    static func withTimeout<T: Sendable>(_ limit: Duration, _ what: String = "A StoreKit call",
                                         _ operation: @escaping @MainActor @Sendable () async throws -> T) async throws -> T {
        let gate = Gate()
        return try await withCheckedThrowingContinuation { continuation in
            let work = Task { @MainActor in
                do {
                    let value = try await operation()
                    if gate.open() { continuation.resume(returning: value) }
                } catch {
                    if gate.open() { continuation.resume(throwing: error) }
                }
            }
            Task {
                try? await Task.sleep(for: limit)
                if gate.open() {
                    work.cancel()
                    continuation.resume(throwing: TimedOut(what: what))
                }
            }
        }
    }

    /// Re-reads the entitlements every `step` until `store.isPro` is `expected`, for at most
    /// `limit`. StoreKit applies an expiry or a refund in the test session asynchronously, so a
    /// fixed number of tries is not enough. Returns whether it got there, plus what the current
    /// entitlements were at the end, to show in a failure message.
    @MainActor
    static func waitForPro(_ expected: Bool, in store: Store, limit: Duration = .seconds(10),
                           step: Duration = .milliseconds(100)) async throws -> (reached: Bool, entitlements: String) {
        let clock = ContinuousClock()
        let deadline = clock.now + limit
        while true {
            try await withTimeout(.seconds(5), "Store.updateEntitlements()") { await store.updateEntitlements() }
            if store.isPro == expected { return (true, "") }
            guard clock.now < deadline else { break }
            try await Task.sleep(for: step)
        }
        let entitlements = try await withTimeout(.seconds(5), "Transaction.currentEntitlements") {
            var lines: [String] = []
            for await result in Transaction.currentEntitlements {
                let t = result.unsafePayloadValue
                var verified = false
                if case .verified = result { verified = true }
                lines.append("\(t.productID) expires \(String(describing: t.expirationDate)) "
                             + "revoked \(String(describing: t.revocationDate)) verified \(verified)")
            }
            return lines.joined(separator: "; ")
        }
        return (false, entitlements)
    }

    /// Lets exactly one caller through.
    private final class Gate: @unchecked Sendable {
        private let lock = NSLock()
        private var opened = false
        func open() -> Bool {
            lock.lock(); defer { lock.unlock() }
            guard !opened else { return false }
            opened = true
            return true
        }
    }
}
