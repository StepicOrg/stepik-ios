import AppMetricaCore
import FirebaseAnalytics
import FirebaseCrashlytics
import Foundation

final class AnalyticsUserProperties: ABAnalyticsServiceProtocol {
    static let shared = AnalyticsUserProperties()

    // MARK: ABAnalyticsServiceProtocol

    func setGroup(test: String, group: String) {
        let userProfile = MutableUserProfile()
        let groupAttribute = ProfileAttribute.customString(test)
        userProfile.apply(groupAttribute.withValue(group))
        AppMetrica.reportUserProfile(userProfile, onFailure: nil)
    }

    // MARK: Public API

    func clearUserDependentProperties() {
        self.setUserID(to: nil)
    }

    func setUserID(to id: Int?) {
        self.setCrashlyticsProperty(key: UserPropertyKey.stepikID.rawValue, value: id)

        let userProfileID: String? = id != nil ? String(id.require()) : nil
        // Update AppMetrica user profile id.
        AppMetrica.userProfileID = userProfileID
        // Update FirebaseAnalytics user profile id.
        FirebaseAnalytics.Analytics.setUserID(userProfileID)
    }

    func updateUserID() {
        self.setUserID(to: AuthInfo.shared.userId)
    }

    func setRemoteConfigUserProperties(_ keysAndValues: [String: Any]) {
        Crashlytics.crashlytics().setCustomKeysAndValues(keysAndValues)
        self.setYandexMetricaProfileAttributes(keysAndValues)
    }

    // MARK: Private API

    private func setCrashlyticsProperty(key: String, value: Any?) {
        if let value = value {
            Crashlytics.crashlytics().setCustomValue(value, forKey: key)
        }
    }

    private func setYandexMetricaProfileAttributes(_ profileAttributes: [String: Any]) {
        let userProfileUpdates = profileAttributes.map { key, value -> UserProfileUpdate in
            if let boolValue = value as? Bool {
                return ProfileAttribute.customBool(key).withValue(boolValue)
            } else if let doubleValue = value as? Double {
                return ProfileAttribute.customNumber(key).withValue(doubleValue)
            } else {
                return ProfileAttribute.customString(key).withValue(String(describing: value))
            }
        }

        let userProfile = MutableUserProfile()
        userProfile.apply(from: userProfileUpdates)
        AppMetrica.reportUserProfile(userProfile) { error in
            print("AnalyticsUserProperties :: AppMetrica :: failed report userProfile with error = \(error)")
        }
    }

    // MARK: Inner Types

    private enum UserPropertyKey: String {
        case stepikID = "stepik_id"
    }
}
