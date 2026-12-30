@testable import Stepic

import Foundation
import Nimble
import XCTest

final class AnalyticsRoutingTests: XCTestCase {
    func testSendsProductEventToFirebaseAndAppMetrica() {
        let engines = Engines()

        engines.analytics.send(.courseUnsubscribed(id: 1, title: "Swift"), forceSend: true)

        for engine in [engines.firebase, engines.appMetrica] {
            expect(engine.events).to(haveCount(1))
            expect(engine.events.first?.name) == "Course unsubscribed"
            expect(engine.events.first?.parameters?["course"] as? Int) == 1
            expect(engine.events.first?.parameters?["title"] as? String) == "Swift"
            expect(engine.events.first?.forceSend) == true
        }
        expect(engines.stepik.events).to(beEmpty())
    }

    func testSendsStepikEventOnlyToStepik() {
        let engines = Engines()

        engines.analytics.send(.buyCoursePressed(id: 1), forceSend: true)

        expect(engines.stepik.events.map(\.name)) == ["buy-course-pressed"]
        expect(engines.stepik.events.first?.forceSend) == true
        expect(engines.firebase.events).to(beEmpty())
        expect(engines.appMetrica.events).to(beEmpty())
    }

    func testPassesParametersToAppMetricaUnchanged() {
        let engines = Engines()
        let longText = String(repeating: "a", count: 101)

        engines.analytics.send(AnalyticsEvent(name: "Event", parameters: ["text": longText, "promo": NSNull()]))

        let parameters = engines.appMetrica.events.first?.parameters
        expect(parameters?["text"] as? String) == longText
        expect(parameters?["promo"]).to(beAKindOf(NSNull.self))
    }
}

private struct Engines {
    let firebase = AnalyticsEngineSpy()
    let appMetrica = AnalyticsEngineSpy()
    let stepik = AnalyticsEngineSpy()

    var analytics: StepikAnalytics {
        StepikAnalytics(
            firebaseAnalyticsEngine: self.firebase,
            appMetricaAnalyticsEngine: self.appMetrica,
            stepikAnalyticsEngine: self.stepik
        )
    }
}

private final class AnalyticsEngineSpy: AnalyticsEngine {
    struct Event {
        let name: String
        let parameters: [String: Any]?
        let forceSend: Bool
    }

    private(set) var events: [Event] = []

    func sendAnalyticsEvent(named name: String, parameters: [String: Any]?, forceSend: Bool) {
        self.events.append(Event(name: name, parameters: parameters, forceSend: forceSend))
    }
}
