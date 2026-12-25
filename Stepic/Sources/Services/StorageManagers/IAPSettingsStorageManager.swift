import Foundation

protocol IAPSettingsStorageManagerProtocol: AnyObject {
    var createCoursePaymentDelay: Double? { get set }
    /// The last purchase confirmed by Stepik. Used only by the debug menu.
    var lastCoursePurchase: DebugPurchase? { get set }
}

final class IAPSettingsStorageManager: IAPSettingsStorageManagerProtocol {
    var createCoursePaymentDelay: Double? {
        get {
            UserDefaults.standard.value(forKey: Key.createCoursePaymentDelay.rawValue) as? Double
        }
        set {
            UserDefaults.standard.setValue(newValue, forKey: Key.createCoursePaymentDelay.rawValue)
        }
    }

    var lastCoursePurchase: DebugPurchase? {
        get {
            UserDefaults.standard.data(forKey: Key.lastCoursePurchase.rawValue)
                .flatMap { try? JSONDecoder().decode(DebugPurchase.self, from: $0) }
        }
        set {
            UserDefaults.standard.set(
                newValue.flatMap { try? JSONEncoder().encode($0) },
                forKey: Key.lastCoursePurchase.rawValue
            )
        }
    }

    private enum Key: String {
        case createCoursePaymentDelay = "iapCreateCoursePaymentDelay"
        case lastCoursePurchase = "iapDebugLastCoursePurchase"
    }
}
