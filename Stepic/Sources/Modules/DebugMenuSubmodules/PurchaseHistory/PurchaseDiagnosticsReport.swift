import Foundation

/// Compares the purchase saved by the app with the StoreKit history.
struct PurchaseDiagnosticsReport {
    private static let maxPurchasesCount = 5

    let savedPurchase: DebugPurchase?
    let storeKitPurchases: [DebugPurchase]

    var text: String {
        var blocks = [String]()

        if let savedPurchase {
            let isInHistory = self.storeKitPurchases.contains { $0.transactionID == savedPurchase.transactionID }
            blocks.append("Last purchase confirmed by Stepik:\n\(self.describe(savedPurchase))")
            blocks.append("Found in StoreKit history: \(isInHistory ? "Yes" : "No")")
        } else {
            blocks.append("Last purchase confirmed by Stepik: None")
        }

        if self.storeKitPurchases.isEmpty {
            blocks.append("Recent StoreKit purchases: None")
        } else {
            blocks.append("Recent StoreKit purchases:")
            blocks += self.storeKitPurchases
                .merged(withSaved: nil)
                .prefix(Self.maxPurchasesCount)
                .map(self.describe)
        }

        return blocks.joined(separator: "\n\n")
    }

    private func describe(_ purchase: DebugPurchase) -> String {
        "\(purchase.productID)\n\(purchase.formattedDetails)" + (purchase.isRefunded ? "\nRefunded" : "")
    }
}
