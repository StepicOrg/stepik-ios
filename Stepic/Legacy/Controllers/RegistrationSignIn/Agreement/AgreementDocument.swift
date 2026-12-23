import UIKit

/// Documents the user has to accept before creating an account.
enum AgreementDocument: CaseIterable {
    case termsOfUse
    case privacyPolicy

    /// Only the Russian documents are legally binding, so the links do not depend on the interface language.
    var urlString: String {
        switch self {
        case .termsOfUse:
            return "https://welcome.stepik.org/ru/terms"
        case .privacyPolicy:
            return "https://welcome.stepik.org/ru/privacy"
        }
    }

    /// The title in the form in which it appears inside the agreement text.
    var linkTitle: String {
        switch self {
        case .termsOfUse:
            return NSLocalizedString("AgreementTermsLinkTitle", comment: "")
        case .privacyPolicy:
            return NSLocalizedString("AgreementPrivacyLinkTitle", comment: "")
        }
    }

    func present(from viewController: UIViewController) {
        WebControllerManager.shared.presentWebControllerWithURLString(
            self.urlString,
            inController: viewController,
            withKey: .externalLink,
            allowsSafari: true,
            backButtonStyle: .done
        )
    }
}
