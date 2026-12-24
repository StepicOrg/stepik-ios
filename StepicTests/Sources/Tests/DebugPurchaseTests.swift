@testable import Stepic
import XCTest

final class DebugPurchaseTests: XCTestCase {
    private func makePurchase(id: UInt64, time: TimeInterval, isRefunded: Bool = false) -> DebugPurchase {
        DebugPurchase(
            transactionID: id,
            productID: "course_tier_\(id)",
            date: Date(timeIntervalSince1970: time),
            details: "Sandbox",
            isRefunded: isRefunded
        )
    }

    func testSavedPurchaseIsAddedWhenStoreKitDoesNotKnowIt() {
        let purchases = [self.makePurchase(id: 1, time: 10), self.makePurchase(id: 3, time: 30)]

        let result = purchases.merged(withSaved: self.makePurchase(id: 2, time: 20))

        XCTAssertEqual(result.map(\.transactionID), [3, 2, 1])
    }

    func testStoreKitPurchaseReplacesSavedOne() {
        // Otherwise a refunded purchase would be offered for refund again
        let refunded = self.makePurchase(id: 1, time: 10, isRefunded: true)

        let result = [refunded].merged(withSaved: self.makePurchase(id: 1, time: 10))

        XCTAssertEqual(result, [refunded])
    }

    func testReportWithoutPurchases() {
        let report = PurchaseDiagnosticsReport(savedPurchase: nil, storeKitPurchases: [])

        XCTAssertEqual(
            report.text,
            "Last purchase confirmed by Stepik: None\n\nRecent StoreKit purchases: None"
        )
    }

    func testReportShowsWhetherSavedPurchaseIsInHistory() {
        let saved = self.makePurchase(id: 1, time: 10)

        let missing = PurchaseDiagnosticsReport(
            savedPurchase: saved,
            storeKitPurchases: [self.makePurchase(id: 2, time: 20)]
        )
        let found = PurchaseDiagnosticsReport(savedPurchase: saved, storeKitPurchases: [saved])

        XCTAssertTrue(missing.text.contains("Found in StoreKit history: No"))
        XCTAssertTrue(found.text.contains("Found in StoreKit history: Yes"))
    }

    func testReportShowsFiveNewestPurchases() {
        let purchases = (1...6).map { self.makePurchase(id: $0, time: TimeInterval($0), isRefunded: $0 == 6) }

        let text = PurchaseDiagnosticsReport(savedPurchase: nil, storeKitPurchases: purchases).text

        XCTAssertFalse(text.contains("course_tier_1\n"))
        XCTAssertTrue(text.contains("course_tier_2\n"))
        XCTAssertEqual(text.components(separatedBy: "Refunded").count, 2)
    }

    func testLastPurchaseIsStored() {
        let storage = IAPSettingsStorageManager()
        let previous = storage.lastCoursePurchase
        defer { storage.lastCoursePurchase = previous }
        let purchase = self.makePurchase(id: 2_000_001_274_207_576, time: 10)

        storage.lastCoursePurchase = purchase
        XCTAssertEqual(IAPSettingsStorageManager().lastCoursePurchase, purchase)

        storage.lastCoursePurchase = nil
        XCTAssertNil(IAPSettingsStorageManager().lastCoursePurchase)
    }
}
