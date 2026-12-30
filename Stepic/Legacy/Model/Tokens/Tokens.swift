import Foundation

final class Tokens {
    var appMetricaToken: String = ""
    var firebaseId: UInt = 0

    static let shared: Tokens = {
        guard let tokens = Tokens(plist: "Tokens") else {
            fatalError("Tokens.plist is missing or has no required keys")
        }
        return tokens
    }()

    private init(appMetricaToken: String, firebaseId: UInt) {
        self.appMetricaToken = appMetricaToken
        self.firebaseId = firebaseId
    }

    private convenience init?(plist: String) {
        let bundle = Bundle(for: type(of: self) as AnyClass)
        guard let path = bundle.path(forResource: plist, ofType: "plist") else {
            return nil
        }
        guard let dic = NSDictionary(contentsOfFile: path) as? [String: Any] else {
            return nil
        }
        guard let appmetrica = dic["AppMetrica"] as? String,
              let firebase = dic["FirebaseAppID"] as? UInt else {
            return nil
        }
        self.init(appMetricaToken: appmetrica, firebaseId: firebase)
    }
}
