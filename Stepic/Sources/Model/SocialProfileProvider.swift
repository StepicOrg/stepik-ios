import Foundation

enum SocialProfileProvider: String {
    case github
    case vk
    case skype
    case telegram
    case website

    var iconName: String {
        switch self {
        case .github:
            return "github"
        default:
            return "social-profile-provider-\(self.rawValue)"
        }
    }
}
