import StoreKit
import WidgetKit
import Observation
import os

/// Isobar Pro subscription state. Only verified transactions count.
@MainActor @Observable
final class Store {
    static let productIDs = ["com.isobar.app.pro.yearly", "com.isobar.app.pro.monthly"]

    private(set) var products: [Product] = []
    private(set) var isPro: Bool
    private(set) var isEligibleForTrial = true
    /// The last product load failed (offline, App Store unavailable); `load()` again to retry.
    private(set) var loadFailed = false

    /// Called when `isPro` changes, so the alert tier and widgets can refresh.
    @ObservationIgnored var onProChanged: (@MainActor () async -> Void)?

    @ObservationIgnored private let snapshots: SnapshotStore
    private static let log = Logger(subsystem: "com.isobar.app", category: "store")

    init(snapshots: SnapshotStore = .shared) {
        self.snapshots = snapshots
        self.isPro = snapshots.isPro
    }

    func load() async {
        do {
            let loaded = try await Product.products(for: Self.productIDs)
            products = loaded.sorted { $0.price > $1.price }
            loadFailed = products.isEmpty
        } catch {
            Self.log.error("Product load failed: \(error.localizedDescription, privacy: .public)")
            loadFailed = products.isEmpty
        }
        if let group = products.first?.subscription?.subscriptionGroupID {
            isEligibleForTrial = await Product.SubscriptionInfo.isEligibleForIntroOffer(for: group)
        }
        await updateEntitlements()
    }

    enum PurchaseOutcome: Equatable { case purchased, cancelled, pending }

    enum PurchaseError: LocalizedError {
        case unverified
        var errorDescription: String? {
            String(localized: "The App Store couldn't verify this purchase. Try again, or restore purchases.")
        }
    }

    /// Throws when the App Store fails or the transaction can't be verified.
    func purchase(_ product: Product) async throws -> PurchaseOutcome {
        let result = try await product.purchase()
        switch result {
        case .success(let verification):
            guard case .verified(let transaction) = verification else {
                Self.log.error("Unverified purchase of \(product.id, privacy: .public)")
                throw PurchaseError.unverified
            }
            await transaction.finish()
            await updateEntitlements()
            return .purchased
        case .pending:
            return .pending
        case .userCancelled:
            return .cancelled
        @unknown default:
            return .cancelled
        }
    }

    /// Syncs with the App Store, then re-reads entitlements either way. Rethrows the sync error
    /// (including the user cancelling the sign-in) for the caller to show.
    func restore() async throws {
        do {
            try await AppStore.sync()
        } catch {
            Self.log.error("Restore failed: \(error.localizedDescription, privacy: .public)")
            await updateEntitlements()
            throw error
        }
        await updateEntitlements()
    }

    func listenForTransactions() -> Task<Void, Never> {
        Task { [weak self] in
            for await update in Transaction.updates {
                guard case .verified(let transaction) = update else { continue }
                await transaction.finish()
                await self?.updateEntitlements()
            }
        }
    }

    func updateEntitlements() async {
        var pro = false
        for await entitlement in Transaction.currentEntitlements {
            guard case .verified(let transaction) = entitlement,
                  Self.productIDs.contains(transaction.productID),
                  transaction.revocationDate == nil else { continue }
            if let expiry = transaction.expirationDate, expiry <= .now { continue }
            pro = true
        }
        #if DEBUG
        if DebugLaunch.forcesPro { pro = true }
        #endif
        let changed = pro != isPro
        isPro = pro
        snapshots.isPro = pro
        guard changed else { return }
        // Widgets read `isPro` from the store; reload them even if the refresh below fails.
        WidgetCenter.shared.reloadAllTimelines()
        await onProChanged?()
    }
}
