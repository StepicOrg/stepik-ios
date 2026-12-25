#if RELEASE
import Foundation
import StoreKit

protocol DebugPurchaseHistoryProviderProtocol: AnyObject {
    /// The last purchase confirmed by Stepik on this device.
    var savedPurchase: DebugPurchase? { get }

    func fetchStoreKitPurchases() async -> [DebugPurchase]
}

final class DebugPurchaseHistoryProvider: DebugPurchaseHistoryProviderProtocol {
    private let iapSettingsStorageManager: IAPSettingsStorageManagerProtocol

    var savedPurchase: DebugPurchase? { self.iapSettingsStorageManager.lastCoursePurchase }

    init(iapSettingsStorageManager: IAPSettingsStorageManagerProtocol = IAPSettingsStorageManager()) {
        self.iapSettingsStorageManager = iapSettingsStorageManager
    }

    func fetchStoreKitPurchases() async -> [DebugPurchase] {
        var purchases = [DebugPurchase]()
        for await result in Transaction.all {
            guard case .verified(let transaction) = result else {
                continue
            }

            purchases.append(
                DebugPurchase(
                    transactionID: transaction.id,
                    productID: transaction.productID,
                    date: transaction.purchaseDate,
                    details: transaction.environment.rawValue,
                    isRefunded: transaction.revocationDate != nil
                )
            )
        }
        return purchases
    }
}
#endif
