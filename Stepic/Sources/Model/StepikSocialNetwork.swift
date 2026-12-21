import Foundation

enum StepikSocialNetwork: String, CaseIterable, UniqueIdentifiable {
    case vk

    var uniqueIdentifier: UniqueIdentifierType { "\(self.rawValue)" }

    var url: URL? {
        switch self {
        case .vk:
            return URL(string: "https://vk.com/rustepik")
        }
    }

    var icon: UIImage? {
        switch self {
        case .vk:
            return UIImage(named: "vk")
        }
    }
}
