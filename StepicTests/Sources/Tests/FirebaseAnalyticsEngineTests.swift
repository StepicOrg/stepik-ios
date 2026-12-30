@testable import Stepic

import Foundation
import Nimble
import XCTest

final class FirebaseAnalyticsEngineTests: XCTestCase {
    func testRemovesEmptyParameters() {
        let promoCode: String? = nil

        let parameters = self.loggedParameters(for: ["promo": promoCode as Any, "null": NSNull(), "course": 1])

        expect(parameters?.keys.sorted()) == ["course"]
    }

    func testRemovesMissingPromoCodeOfPurchaseEvent() {
        let event = AnalyticsEvent.courseBuyPressed(id: 1, source: .courseScreen, isWishlisted: false, promoCode: nil)

        let parameters = self.loggedParameters(for: event.parameters)

        expect(parameters?.keys.sorted()) == ["course", "is_wishlisted", "source"]
    }

    func testTruncatesPurchaseErrorDescription() {
        let event = AnalyticsEvent.courseBuyCourseIAPFlowFailure(
            id: 1,
            errorType: "error",
            errorDescription: String(repeating: "a", count: 300)
        )

        let message = self.loggedParameters(for: event.parameters)?["message"] as? String

        expect(message) == String(repeating: "a", count: 100)
    }

    func testKeepsStringOfMaximumLength() {
        let text = String(repeating: "я", count: 100)

        expect(self.loggedParameters(for: ["text": text])?["text"] as? String) == text
    }

    func testTruncatesStringOverMaximumLength() {
        let text = String(repeating: "я", count: 101)

        expect(self.loggedParameters(for: ["text": text])?["text"] as? String) == String(text.dropLast())
    }

    func testTruncatesOptionalString() {
        let text: String? = String(repeating: "a", count: 101)

        let value = self.loggedParameters(for: ["text": text as Any])?["text"] as? String

        expect(value) == String(repeating: "a", count: 100)
    }

    func testDoesNotSplitCharacterWhenTruncating() {
        let prefix = String(repeating: "a", count: 99)

        expect(self.loggedParameters(for: ["text": prefix + "👍🏽"])?["text"] as? String) == prefix
    }

    func testKeepsOrdinaryValuesAndNormalizesNames() {
        var loggedName: String?
        var loggedParameters: [String: Any]?
        let engine = FirebaseAnalyticsEngine { name, parameters in
            loggedName = name
            loggedParameters = parameters
        }

        engine.sendAnalyticsEvent(
            named: "Buy course",
            parameters: ["Course ID": 1, "price": 9.5, "is_wishlisted": false, "source": "", "promo": "SALE"],
            forceSend: false
        )

        expect(loggedName) == "buy_course"
        expect(loggedParameters?.keys.sorted()) == ["course_id", "is_wishlisted", "price", "promo", "source"]
        expect(loggedParameters?["course_id"] as? Int) == 1
        expect(loggedParameters?["price"] as? Double) == 9.5
        expect(loggedParameters?["is_wishlisted"] as? Bool) == false
        expect((loggedParameters?["source"] as? String)?.isEmpty) == true
        expect(loggedParameters?["promo"] as? String) == "SALE"
    }

    func testKeepsMissingParameters() {
        XCTAssertNil(self.loggedParameters(for: nil))
    }

    private func loggedParameters(for parameters: [String: Any]?) -> [String: Any]? {
        var result: [String: Any]?
        let engine = FirebaseAnalyticsEngine { _, parameters in result = parameters }
        engine.sendAnalyticsEvent(named: "event", parameters: parameters, forceSend: false)
        return result
    }
}
