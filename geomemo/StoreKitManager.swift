import StoreKit
import SwiftUI
import Combine

// MARK: - StoreKitManager

@MainActor
class StoreKitManager: ObservableObject {

    static let shared = StoreKitManager()

    /// App Store Connect で登録する Non-Consumable の Product ID
    static let proProductID = "com.yokuro.geomemo.pro"

    @Published var isPro: Bool = false
    @Published var proProduct: Product?
    @Published var isLoadingProducts: Bool = true
    /// 起動後、購入状態（`isPro`）の確認が一度終わったか。外からの作成の要求で上限の判定をする前に待つ。
    @Published private(set) var hasResolvedProStatus: Bool = false
    @Published var purchaseInProgress: Bool = false
    @Published var purchaseError: String?

    private var transactionListener: Task<Void, Error>?

    init() {
        transactionListener = listenForTransactions()
        Task {
            await loadProducts()
            await refreshProStatus()
            hasResolvedProStatus = true
        }
    }

    /// 購入状態の確認が済むまで待つ（最大 `timeout` 秒）。
    func waitForProStatus(timeout: TimeInterval = 5) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !hasResolvedProStatus && Date() < deadline {
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    deinit {
        transactionListener?.cancel()
    }

    // MARK: - Product Loading

    func loadProducts() async {
        isLoadingProducts = true
        #if DEBUG
        if CommandLine.arguments.contains("-UITestEmptyProducts") || UITestConfig.isOffline {
            isLoadingProducts = false
            purchaseError = String(localized: "Product not available. Please try again later.")
            return
        }
        #endif
        do {
            let products = try await Product.products(for: [Self.proProductID])
            proProduct = products.first
            if products.isEmpty {
                purchaseError = String(localized: "Product not available. Please try again later.")
            }
        } catch {
            purchaseError = String(localized: "Failed to load product. Please check your connection and try again.")
            print("[StoreKit] Failed to load products: \(error)")
        }
        isLoadingProducts = false
    }

    // MARK: - Purchase

    func purchase() async {
        guard let product = proProduct else {
            purchaseError = String(localized: "Product not available. Please try again.")
            return
        }
        purchaseInProgress = true
        purchaseError = nil
        defer { purchaseInProgress = false }

        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                let transaction = try checkVerified(verification)
                await transaction.finish()
                isPro = true
            case .userCancelled:
                break
            case .pending:
                purchaseError = String(localized: "Purchase is pending approval.")
            @unknown default:
                break
            }
        } catch {
            purchaseError = error.localizedDescription
            print("[StoreKit] Purchase failed: \(error)")
        }
    }

    // MARK: - Restore

    func restore() async {
        purchaseInProgress = true
        purchaseError = nil
        defer { purchaseInProgress = false }

        do {
            try await AppStore.sync()
            await refreshProStatus()
        } catch {
            purchaseError = error.localizedDescription
            print("[StoreKit] Restore failed: \(error)")
        }
    }

    // MARK: - Status Check

    func refreshProStatus() async {
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result else { continue }
            if transaction.productID == Self.proProductID && transaction.revocationDate == nil {
                isPro = true
                return
            }
        }
        // 既存のトランザクションが見つからなければ Free
        #if DEBUG
        // 実機 Development build では Sandbox 課金が通せないため、
        // DEBUG ビルドではデフォルトで Pro 機能を解放して CloudKit Schema
        // 生成・QA を行えるようにする。
        // Free 状態をデバッグしたい場合は scheme の Arguments に
        // "-noProOverride" を追加すると通常の Free 動作になる。
        if !CommandLine.arguments.contains("-noProOverride") {
            isPro = true
            return
        }
        #endif
        isPro = false
    }

    // MARK: - Transaction Listener

    private func listenForTransactions() -> Task<Void, Error> {
        // @MainActor isolated な static を detached task 内で参照しないよう先に捕捉する。
        let proID = Self.proProductID
        return Task.detached { [weak self] in
            for await result in Transaction.updates {
                guard let self else { return }
                if case .verified(let transaction) = result {
                    await transaction.finish()
                    guard transaction.productID == proID else { continue }
                    // 返金・期限切れも反映する。盲目的に true にすると refund 後も Pro のまま残る。
                    let stillActive = transaction.revocationDate == nil
                        && (transaction.expirationDate.map { $0 > Date() } ?? true)
                    await MainActor.run { self.isPro = stillActive }
                }
            }
        }
    }

    // MARK: - Verification

    private func checkVerified<T>(_ result: VerificationResult<T>) throws -> T {
        switch result {
        case .unverified(_, let error):
            throw error
        case .verified(let value):
            return value
        }
    }
}

// MARK: - Free Tier Limit

extension GeoMemoLimits {
    static let freeMemoLimit = MemoLimitPolicy.freeMemoLimit
}
