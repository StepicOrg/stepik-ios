import Foundation

/// A purchase shown in the debug menu.
struct DebugPurchase: Codable, Equatable {
    let transactionID: UInt64
    let productID: String
    let date: Date
    /// App Store environment or the payment registered on Stepik.
    let details: String
    var isRefunded = false

    var formattedDetails: String {
        "\(self.transactionID) · \(self.details)\n\(self.date.formatted(date: .abbreviated, time: .shortened))"
    }
}

extension Array where Element == DebugPurchase {
    /// Newest first. StoreKit hides finished consumables before iOS 18, so the purchase saved by the app is added
    /// if StoreKit does not know about it.
    func merged(withSaved savedPurchase: DebugPurchase?) -> [DebugPurchase] {
        var purchases = self
        if let savedPurchase,
           !purchases.contains(where: { $0.transactionID == savedPurchase.transactionID }) {
            purchases.append(savedPurchase)
        }
        return purchases.sorted { $0.date > $1.date }
    }
}
