import Foundation

enum SocialProvider: Int, CaseIterable {
    case apple
    case vk
    case google
    case gitHub

    var info: SocialProviderInfo {
        switch self {
        case .apple:
            let appleIDSocialSDKProvider: SocialSDKProvider? = {
                if #available(iOS 13.0, *) {
                    return AppleIDSocialSDKProvider()
                } else {
                    return nil
                }
            }()

            return SocialProviderInfo(
                name: self.name,
                amplitudeName: self.amplitudeName,
                image: UIImage(named: "siwa"),
                registerURL: URL(string: StepikApplicationsInfo.stepikURL),
                socialSDKProvider: appleIDSocialSDKProvider
            )
        case .vk:
            return SocialProviderInfo(
                name: self.name,
                amplitudeName: self.amplitudeName,
                image: UIImage(named: "vk"),
                registerURL: self.makeRegisterURL(path: "vk"),
                socialSDKProvider: VKSocialSDKProvider.instance
            )
        case .google:
            return SocialProviderInfo(
                name: self.name,
                amplitudeName: self.amplitudeName,
                image: UIImage(named: "google"),
                registerURL: self.makeRegisterURL(path: "google"),
                socialSDKProvider: GoogleIDSocialSDKProvider.instance
            )
        case .gitHub:
            return SocialProviderInfo(
                name: self.name,
                amplitudeName: self.amplitudeName,
                image: UIImage(named: "github-light"),
                registerURL: self.makeRegisterURL(path: "github")
            )
        }
    }

    var name: String {
        switch self {
        case .apple:
            return "Apple"
        case .vk:
            return "VK"
        case .google:
            return "Google"
        case .gitHub:
            return "GitHub"
        }
    }

    var amplitudeName: String {
        switch self {
        case .apple:
            return "apple"
        case .vk:
            return "vk"
        case .google:
            return "google"
        case .gitHub:
            return "github"
        }
    }

    private func makeRegisterURL(path: String) -> URL? {
        guard let clientID = StepikApplicationsInfo.social?.clientId else {
            return nil
        }

        let authorizePath = "%2Foauth2%2Fauthorize%2F%3Fclient_id%3D\(clientID)%26response_type%3Dcode"
        return URL(string: "https://stepik.org/accounts/\(path)/login?next=\(authorizePath)")
    }
}

struct SocialProviderInfo {
    var image: UIImage?
    var registerURL: URL?
    var name: String
    var socialSDKProvider: SocialSDKProvider?
    var amplitudeName: String

    init(
        name: String,
        amplitudeName: String,
        image: UIImage?,
        registerURL: URL?,
        socialSDKProvider: SocialSDKProvider? = nil
    ) {
        self.name = name
        self.image = image
        self.registerURL = registerURL
        self.socialSDKProvider = socialSDKProvider
        self.amplitudeName = amplitudeName
    }
}
