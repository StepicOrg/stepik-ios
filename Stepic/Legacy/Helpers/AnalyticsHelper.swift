import AppMetricaCore
import Firebase
import FirebaseCore
import UIKit

final class AnalyticsHelper {
    static var sharedHelper = AnalyticsHelper()

    func setupAnalytics() {
        FirebaseApp.configure()

        if let configuration = AppMetricaConfiguration(apiKey: Tokens.shared.appMetricaToken) {
            AppMetrica.activate(with: configuration)
        } else {
            #if DEBUG
            print("AnalyticsHelper :: failed to initialize AppMetrica")
            #endif
        }
    }
}
