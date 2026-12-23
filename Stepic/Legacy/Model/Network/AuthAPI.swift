import Alamofire
import PromiseKit
import SwiftyJSON
import UIKit

enum SignInError: Error {
    case manyAttempts, noAppWithCredentials, invalidEmailAndPassword, badConnection
    case existingEmail(provider: String?, email: String?)
    case noEmail(provider: String?)
    case other(error: Error?, code: Int?, message: String?)
}

enum SignUpError: Error {
    var firstError: String? {
        switch self {
        case .validation(let email, let firstName, let lastName, let password):
            return [email, firstName, lastName, password].compactMap { $0 }.first
        default:
            return nil
        }
    }

    case validation(email: String?, firstName: String?, lastName: String?, password: String?)
    case other(error: Error?, code: Int?, message: String?)
}

enum TokenRefreshError: Error {
    case noAccess
    case noAppWithCredentials
    case other
}

final class AuthAPI {
    private let manager: Alamofire.Session

    init(timeoutIntervalForRequest: TimeInterval = 15) {
        let configuration = StepikURLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = timeoutIntervalForRequest
        self.manager = Alamofire.Session(configuration: configuration)
    }

    func signInWithCode(_ code: String) -> Promise<(StepikToken, AuthorizationType)> {
        Promise { seal in
            guard let socialInfo = StepikApplicationsInfo.social else {
                throw SignInError.noAppWithCredentials
            }

            let headers: HTTPHeaders = [
                .stepikAuthContentType,
                .stepikUserAgent,
                .authorization("Basic \(socialInfo.credentials)")
            ]

            let params = [
                "grant_type": "authorization_code",
                "code": code,
                "redirect_uri": socialInfo.redirectUri
            ]

            self.manager.request(
                "\(StepikApplicationsInfo.oauthURL)/token/",
                method: .post,
                parameters: params,
                headers: headers
            ).responseSwiftyJSON { response in
                switch response.result {
                case .failure(let error):
                    switch error {
                    case .sessionTaskFailed(let sessionError):
                        if let urlError = sessionError as? URLError {
                            if urlError.code == .notConnectedToInternet {
                                seal.reject(SignInError.badConnection)
                            } else {
                                seal.reject(SignInError.other(error: urlError, code: nil, message: nil))
                            }
                        } else {
                            seal.reject(SignInError.other(error: error, code: nil, message: nil))
                        }
                    default:
                        seal.reject(SignInError.other(error: error, code: nil, message: nil))
                    }
                case .success(let json):
                    let token = StepikToken(json: json)
                    seal.fulfill((token, AuthorizationType.code))
                }
            }
        }
    }

    func signInWithAccount(email: String, password: String) -> Promise<(StepikToken, AuthorizationType)> {
        Promise { seal in
            guard let passwordInfo = StepikApplicationsInfo.password else {
                throw SignInError.noAppWithCredentials
            }

            let headers: HTTPHeaders = [
                .stepikAuthContentType,
                .stepikUserAgent,
                .authorization("Basic \(passwordInfo.credentials)")
            ]

            let params = [
                "grant_type": "password",
                "password": password,
                "username": email
            ]

            self.manager.request(
                "\(StepikApplicationsInfo.oauthURL)/token/",
                method: .post,
                parameters: params,
                headers: headers
            ).responseSwiftyJSON { response in
                switch response.result {
                case .failure(let error):
                    switch error {
                    case .sessionTaskFailed(let sessionError):
                        if let urlError = sessionError as? URLError {
                            if urlError.code == .notConnectedToInternet {
                                seal.reject(SignInError.badConnection)
                            } else {
                                seal.reject(SignInError.other(error: urlError, code: nil, message: nil))
                            }
                        } else {
                            seal.reject(SignInError.other(error: error, code: nil, message: nil))
                        }
                    default:
                        seal.reject(SignInError.other(error: error, code: nil, message: nil))
                    }
                case .success(let json):
                    if let requestResponse = response.response,
                       !(200...299 ~= requestResponse.statusCode) {
                        switch requestResponse.statusCode {
                        case 497:
                            seal.reject(SignInError.manyAttempts)
                        case 401:
                            seal.reject(SignInError.invalidEmailAndPassword)
                        default:
                            seal.reject(
                                SignInError.other(
                                    error: nil,
                                    code: requestResponse.statusCode,
                                    message: json["error"].string
                                )
                            )
                        }
                    }

                    let token = StepikToken(json: json)

                    seal.fulfill((token, AuthorizationType.password))
                }
            }
        }
    }

    func refreshToken(with refreshToken: String, authorizationType: AuthorizationType) -> Promise<StepikToken> {
        func logRefreshError(statusCode: Int?, message: String?) {
            StepikAnalytics.shared.send(.errorsTokenRefresh(message: message, statusCode: statusCode))
        }

        return Promise { seal in
            var credentials = ""
            switch authorizationType {
            case .none:
                throw TokenRefreshError.other
            case .code:
                guard let socialInfo = StepikApplicationsInfo.social else {
                    throw TokenRefreshError.noAppWithCredentials
                }
                credentials = socialInfo.credentials
            case .password:
                guard let passwordInfo = StepikApplicationsInfo.password else {
                    throw TokenRefreshError.noAppWithCredentials
                }
                credentials = passwordInfo.credentials
            }

            let headers: HTTPHeaders = [
                .stepikAuthContentType,
                .stepikUserAgent,
                .authorization("Basic \(credentials)")
            ]

            let params: Parameters = [
                "grant_type": "refresh_token",
                "refresh_token": refreshToken
            ]

            self.manager.request(
                "\(StepikApplicationsInfo.oauthURL)/token/",
                method: .post,
                parameters: params,
                headers: headers
            ).responseSwiftyJSON { response in
                switch response.result {
                case .failure(let error):
                    logRefreshError(
                        statusCode: response.response?.statusCode,
                        message: "Error \(error.localizedDescription) while refreshing"
                    )
                    seal.reject(TokenRefreshError.other)
                case .success(let json):
                    let token = StepikToken(json: json)

                    if token.accessToken.isEmpty {
                        logRefreshError(
                            statusCode: response.response?.statusCode,
                            message: "Error after getting empty access token"
                        )

                        if response.response?.statusCode == 401 {
                            seal.reject(TokenRefreshError.noAccess)
                        } else {
                            seal.reject(TokenRefreshError.other)
                        }
                    }

                    seal.fulfill(token)
                }
            }
        }
    }

    /// - Parameter isSubscribedForMarketing: The user's choice, or `nil` if the user was not asked.
    func signUpWithAccount(
        firstname: String,
        lastname: String,
        email: String,
        password: String,
        isSubscribedForMarketing: Bool?
    ) -> Promise<Void> {
        Promise { seal in
            // FIXME: AuthInfo dependency
            let headers = AuthInfo.shared.initialHTTPHeaders

            var user: Parameters = [
                "first_name": firstname,
                "last_name": lastname,
                "email": email,
                "password": password
            ]
            if let isSubscribedForMarketing {
                user[Profile.JSONKey.subscribedForMarketing.rawValue] = isSubscribedForMarketing
            }

            let params: Parameters = ["user": user]

            manager.request(
                "\(StepikApplicationsInfo.apiURL)/users",
                method: .post,
                parameters: params,
                encoding: JSONEncoding.default,
                headers: headers
            ).responseSwiftyJSON { response in
                switch response.result {
                case .failure(let error):
                    seal.reject(SignUpError.other(error: error, code: nil, message: nil))
                case .success(let json):
                    if let requestResponse = response.response,
                       !(200...299 ~= requestResponse.statusCode) {
                        switch requestResponse.statusCode {
                        case 400:
                            seal.reject(
                                SignUpError.validation(
                                    email: json["email"].array?[0].string,
                                    firstName: json["first_name"].array?[0].string,
                                    lastName: json["last_name"].array?[0].string,
                                    password: json["password"].array?[0].string
                                )
                            )
                        default:
                            seal.reject(
                                SignUpError.other(
                                    error: nil,
                                    code: requestResponse.statusCode,
                                    message: json["error"].string
                                )
                            )
                        }
                    }
                    seal.fulfill(())
                }
            }
        }
    }

    func signUpWithSocialCredential(
        credential: SocialSDKCredential,
        provider: String
    ) -> Promise<(StepikToken, AuthorizationType)> {
        Promise { seal in
            guard let socialInfo = StepikApplicationsInfo.social else {
                throw SignInError.noAppWithCredentials
            }

            var params: Parameters = [
                "provider": provider,
                "code": credential.token,
                "grant_type": "authorization_code",
                "redirect_uri": "\(socialInfo.redirectUri)",
                "code_type": "access_token"
            ]

            if provider == "apple" {
                params["id_token"] = credential.identityToken.require()

                var userDict: JSONDictionary = [:]
                var nameDict: JSONDictionary = [:]

                if let firstName = credential.firstName {
                    nameDict["firstName"] = firstName
                }
                if let lastName = credential.lastName {
                    nameDict["lastName"] = lastName
                }

                if !nameDict.isEmpty {
                    userDict["name"] = nameDict
                }

                if let email = credential.email {
                    userDict["email"] = email
                }

                params["user"] = userDict
            } else if let email = credential.email {
                params["email"] = email
            }

            let headers: HTTPHeaders = [
                .stepikUserAgent,
                .authorization("Basic \(socialInfo.credentials)")
            ]

            self.manager.request(
                "\(StepikApplicationsInfo.oauthURL)/social-token/",
                method: .post,
                parameters: params,
                encoding: URLEncoding.default,
                headers: headers
            ).responseSwiftyJSON { response in
                switch response.result {
                case .failure(let error):
                    switch error {
                    case .sessionTaskFailed(let sessionError):
                        if let urlError = sessionError as? URLError {
                            if urlError.code == .notConnectedToInternet {
                                seal.reject(SignInError.badConnection)
                            } else {
                                seal.reject(SignInError.other(error: urlError, code: nil, message: nil))
                            }
                        } else {
                            seal.reject(SignInError.other(error: error, code: nil, message: nil))
                        }
                    default:
                        seal.reject(SignInError.other(error: error, code: nil, message: nil))
                    }
                case .success(let json):
                    if json["error"] != JSON.null {
                        switch json["error"].stringValue {
                        case "social_signup_with_existing_email":
                            seal.reject(
                                SignInError.existingEmail(
                                    provider: json["provider"].string,
                                    email: json["email"].string
                                )
                            )
                        case "social_signup_without_email":
                            seal.reject(SignInError.noEmail(provider: json["provider"].string))
                        default:
                            seal.reject(
                                SignInError.other(
                                    error: nil,
                                    code: response.response?.statusCode,
                                    message: json["error"].string
                                )
                            )
                        }
                    }

                    let token = StepikToken(json: json)

                    seal.fulfill((token, AuthorizationType.code))
                }
            }
        }
    }
}

extension AuthAPI {
    /// Returns the server time from the `Date` header. It is never earlier than the moment of the call.
    func fetchServerDate() -> Promise<Date> {
        Promise { seal in
            self.manager.request(
                "\(StepikApplicationsInfo.apiURL)/stepics/1",
                method: .head,
                headers: [.stepikUserAgent]
            ) { request in
                request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
                request.httpShouldHandleCookies = false
            }.response { response in
                if let error = response.error {
                    seal.reject(error)
                } else if let date = response.response?.serverDate {
                    seal.fulfill(date)
                } else {
                    seal.reject(ServerDateError.noDate)
                }
            }
        }
    }

    enum ServerDateError: Error {
        case noDate
    }
}

extension HTTPURLResponse {
    /// The time when the server sent the response, `nil` if it is unknown or the response comes from a cache.
    var serverDate: Date? {
        guard self.value(forHTTPHeaderField: "Age") == nil else {
            return nil
        }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        return self.value(forHTTPHeaderField: "Date").flatMap(formatter.date(from:))
    }
}

// Welcome to the legacy world!
// TODO: remove this extension after global refactoring
extension AuthAPI {
    @available(*, deprecated, message: "Legacy method with callbacks")
    @discardableResult
    func logInWithUsername(
        _ username: String,
        password: String,
        success: @escaping (_ token: StepikToken) -> Void,
        failure: @escaping (_ error: SignInError) -> Void
    ) -> Request? {
        self.signInWithAccount(email: username, password: password).done { token, authorizationType in
            AuthInfo.shared.authorizationType = authorizationType
            success(token)
        }.catch { error in
            if let typedError = error as? SignInError {
                failure(typedError)
            } else {
                failure(SignInError.other(error: error, code: nil, message: nil))
            }
        }
        return nil
    }

    @available(*, deprecated, message: "Legacy method with callbacks")
    @discardableResult
    func refreshTokenWith(
        _ refreshToken: String,
        success: @escaping (_ token: StepikToken) -> Void,
        failure: @escaping (_ error: TokenRefreshError) -> Void
    ) -> Request? {
        self.refreshToken(with: refreshToken, authorizationType: AuthInfo.shared.authorizationType).done { token in
            success(token)
        }.catch { error in
            if let typedError = error as? TokenRefreshError {
                failure(typedError)
            } else {
                failure(TokenRefreshError.other)
            }
        }
        return nil
    }
}
