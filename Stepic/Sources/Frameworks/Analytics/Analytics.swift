import Foundation

protocol Analytics {
    func send(_ event: AnalyticsEvent, forceSend: Bool)
}

extension Analytics {
    func send(_ event: AnalyticsEvent) {
        self.send(event, forceSend: false)
    }

    func send(_ events: AnalyticsEvent..., forceSend: Bool = false) {
        events.forEach { event in
            self.send(event, forceSend: forceSend)
        }
    }
}

final class StepikAnalytics: Analytics {
    static let shared = StepikAnalytics()

    private let firebaseAnalyticsEngine: AnalyticsEngine
    private let appMetricaAnalyticsEngine: AnalyticsEngine
    private let stepikAnalyticsEngine: AnalyticsEngine

    init(
        firebaseAnalyticsEngine: AnalyticsEngine = FirebaseAnalyticsEngine(),
        appMetricaAnalyticsEngine: AnalyticsEngine = AppMetricaAnalyticsEngine(),
        stepikAnalyticsEngine: AnalyticsEngine = StepikAnalyticsEngine()
    ) {
        self.firebaseAnalyticsEngine = firebaseAnalyticsEngine
        self.appMetricaAnalyticsEngine = appMetricaAnalyticsEngine
        self.stepikAnalyticsEngine = stepikAnalyticsEngine
    }

    func send(_ event: AnalyticsEvent, forceSend: Bool) {
        // Stepik events go only to the Stepik backend, all the others go to FirebaseAnalytics and AppMetrica.
        if event is StepikAnalyticsEvent {
            self.stepikAnalyticsEngine.sendAnalyticsEvent(
                named: event.name,
                parameters: event.parameters,
                forceSend: forceSend
            )
        } else {
            self.firebaseAnalyticsEngine.sendAnalyticsEvent(
                named: event.name,
                parameters: event.parameters,
                forceSend: forceSend
            )
            self.appMetricaAnalyticsEngine.sendAnalyticsEvent(
                named: event.name,
                parameters: event.parameters,
                forceSend: forceSend
            )
        }
    }
}
