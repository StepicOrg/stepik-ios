import Foundation
import PromiseKit
import UIKit

struct SocialProviderViewData {
    let image: UIImage?
    let name: String
    let id: Int // id in SocialProvider
}

protocol SocialAuthView: AnyObject {
    var state: SocialAuthState { get set }

    func set(providers: [SocialProviderViewData])
    func update(with result: SocialAuthResult)

    func presentWebController(with url: URL)
    func dismissWebController()
}

enum SocialAuthResult {
    case success, error, existingEmail(email: String), noEmail, badConnection
}

enum SocialAuthState {
    case normal, loading
}

final class SocialAuthPresenter {
    weak var view: SocialAuthView?

    private let stepicsAPI: StepicsAPI
    private let authAPI: AuthAPI
    private let notificationStatusesAPI: NotificationStatusesAPI
    private let analytics: Analytics
    private let marketingSubscriptionService: MarketingSubscriptionServiceProtocol

    var pendingAuthProviderInfo: SocialProviderInfo?
    /// The choice made before the authorization, `nil` if the user was not asked.
    private var pendingIsSubscribedForMarketing: Bool?
    private var authorizationStartDate = Date()
    private var authorizationTiming: SocialAuthorizationTiming?

    var socialAuthHeaderString: String { NSLocalizedString("SignInTitleSocial", comment: "") }

    init(
        authAPI: AuthAPI,
        stepicsAPI: StepicsAPI,
        notificationStatusesAPI: NotificationStatusesAPI,
        analytics: Analytics,
        marketingSubscriptionService: MarketingSubscriptionServiceProtocol = MarketingSubscriptionService.default,
        view: SocialAuthView
    ) {
        self.authAPI = authAPI
        self.stepicsAPI = stepicsAPI
        self.notificationStatusesAPI = notificationStatusesAPI
        self.analytics = analytics
        self.marketingSubscriptionService = marketingSubscriptionService
        self.view = view

        // TODO: create NSNotification.Name extension
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(self.didAuthCodeReceive(_:)),
            name: NSNotification.Name(rawValue: "ReceivedAuthorizationCodeNotification"),
            object: nil
        )
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    func update() {
        let providersInfo: [SocialProviderViewData] = SocialProvider.allCases.compactMap {
            if $0 == .apple && !StepikApplicationsInfo.SocialInfo.isSignInWithAppleAvailable {
                return nil
            } else {
                return SocialProviderViewData(image: $0.info.image, name: $0.name, id: $0.rawValue)
            }
        }
        view?.set(providers: providersInfo)
    }

    func logIn(with providerId: Int, isSubscribedForMarketing: Bool?) {
        guard let providerInfo = SocialProvider(rawValue: providerId)?.info else {
            print("social auth: provider with id = \(providerId) not found")
            self.view?.update(with: .error)
            return
        }

        self.pendingAuthProviderInfo = providerInfo
        self.pendingIsSubscribedForMarketing = isSubscribedForMarketing
        self.authorizationStartDate = Date()
        self.authorizationTiming = nil

        guard let sdkProvider = providerInfo.socialSDKProvider else {
            if let registerURL = providerInfo.registerURL {
                self.view?.presentWebController(with: registerURL)
            } else {
                self.view?.update(with: .error)
            }
            return
        }

        if let sdkProvider = sdkProvider as? VKSocialSDKProvider,
           let vkViewDelegate = self.view as? VKSocialSDKProviderDelegate {
            sdkProvider.delegate = vkViewDelegate
        }

        if let appleIDSDKProvider = sdkProvider as? AppleIDSocialSDKProvider {
            appleIDSDKProvider.presentationSource = self.view as? UIViewController
        }

        if let googleSDKProvider = sdkProvider as? GoogleIDSocialSDKProvider,
           let googleIDSocialSDKDelegate = self.view as? GoogleIDSocialSDKProviderDelegate {
            googleSDKProvider.delegate = googleIDSocialSDKDelegate
        }

        sdkProvider.getAccessInfo().then { credential -> Promise<(StepikToken, AuthorizationType, serverDate: Date?)> in
            self.authAPI.signUpWithSocialCredential(credential: credential, provider: sdkProvider.name)
        }.then { token, authorizationType, serverDate -> Promise<User> in
            AuthInfo.shared.token = token
            AuthInfo.shared.authorizationType = authorizationType
            self.updateAuthorizationTiming(serverDate: serverDate)

            NotificationsRegistrationService().renewDeviceToken()

            return self.stepicsAPI.retrieveCurrentUser()
        }.then { user -> Promise<NotificationsStatus> in
            AuthInfo.shared.user = user
            User.removeAllExcept(user)
            self.savePendingMarketingChoice(for: user)

            if user.didJustRegister {
                self.analytics.send(.signUpSucceeded(source: .social(providerInfo)))
            } else {
                self.analytics.send(.signInSucceeded(source: .social(providerInfo)))
            }

            self.pendingAuthProviderInfo = nil
            self.view?.update(with: .success)

            return self.notificationStatusesAPI.retrieve()
        }.done { result in
            NotificationsBadgesManager.shared.set(number: result.totalCount)
        }.catch { error in
            switch error {
            case is SocialSDKError:
                print("social auth: error while social auth")
                self.view?.update(with: .error)
            case is NetworkError:
                print("social auth: successfully signed in, but could not get user")
                self.analytics.send(.signInSucceeded(source: .social(providerInfo)))
                self.view?.update(with: .success)
            case SignInError.existingEmail(_, let email):
                self.view?.update(with: .existingEmail(email: email ?? ""))
            case SignInError.noEmail(provider: _):
                self.view?.update(with: .noEmail)
            default:
                self.view?.update(with: .error)
            }
        }
    }

    private func updateAuthorizationTiming(serverDate: Date?) {
        self.authorizationTiming = SocialAuthorizationTiming(
            startDate: self.authorizationStartDate,
            responseDate: Date(),
            serverResponseDate: serverDate
        )
    }

    private func savePendingMarketingChoice(for user: User) {
        if let isSubscribed = self.pendingIsSubscribedForMarketing, let authorization = self.authorizationTiming {
            self.marketingSubscriptionService.saveSignUpChoice(
                isSubscribed: isSubscribed,
                for: user,
                authorization: authorization
            )
        }
        self.pendingIsSubscribedForMarketing = nil
    }

    @objc
    private func didAuthCodeReceive(_ notification: NSNotification) {
        print("social auth: auth code received")

        // TODO: async?
        view?.dismissWebController()

        self.analytics.send(.socialAuthDidReceiveCode)
        auth(with: notification.userInfo?["code"] as? String ?? "")
    }

    private func auth(with code: String) {
        view?.state = .loading

        let providerInfo = self.pendingAuthProviderInfo

        authAPI.signInWithCode(code).then { token, authorizationType, serverDate -> Promise<User> in
            AuthInfo.shared.token = token
            AuthInfo.shared.authorizationType = authorizationType
            self.updateAuthorizationTiming(serverDate: serverDate)

            NotificationsRegistrationService().renewDeviceToken()

            return self.stepicsAPI.retrieveCurrentUser()
        }.then { user -> Promise<NotificationsStatus> in
            AuthInfo.shared.user = user
            User.removeAllExcept(user)
            self.savePendingMarketingChoice(for: user)

            if let pendingAuthProviderInfo = self.pendingAuthProviderInfo {
                if user.didJustRegister {
                    self.analytics.send(.signUpSucceeded(source: .social(pendingAuthProviderInfo)))
                } else {
                    self.analytics.send(.signInSucceeded(source: .social(pendingAuthProviderInfo)))
                }
            }
            self.pendingAuthProviderInfo = nil

            self.view?.update(with: .success)
            return self.notificationStatusesAPI.retrieve()
        }.done { result in
            NotificationsBadgesManager.shared.set(number: result.totalCount)
        }.catch { error in
            switch error {
            case is NetworkError:
                print("social auth: successfully signed in, but could not get user")
                if let providerInfo = providerInfo {
                    self.analytics.send(.signInSucceeded(source: .social(providerInfo)))
                }
                self.view?.update(with: .success)
            case SignInError.badConnection:
                self.view?.update(with: .badConnection)
            default:
                self.view?.update(with: .error)
            }
        }
    }
}
