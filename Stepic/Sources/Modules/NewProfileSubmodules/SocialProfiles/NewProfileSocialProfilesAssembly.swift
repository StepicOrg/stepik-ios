import UIKit

final class NewProfileSocialProfilesAssembly: Assembly {
    var moduleInput: NewProfileSubmoduleProtocol?

    private weak var moduleOutput: NewProfileSocialProfilesOutputProtocol?

    init(output: NewProfileSocialProfilesOutputProtocol? = nil) {
        self.moduleOutput = output
    }

    func makeModule() -> UIViewController {
        let provider = NewProfileSocialProfilesProvider(
            socialProfilesNetworkService: SocialProfilesNetworkService(socialProfilesAPI: SocialProfilesAPI()),
            socialProfilesPersistenceService: SocialProfilesPersistenceService(),
            usersPersistenceService: UsersPersistenceService()
        )
        let presenter = NewProfileSocialProfilesPresenter()
        let interactor = NewProfileSocialProfilesInteractor(presenter: presenter, provider: provider)
        let viewController = NewProfileSocialProfilesViewController(interactor: interactor)

        presenter.viewController = viewController
        self.moduleInput = interactor
        interactor.moduleOutput = self.moduleOutput

        return viewController
    }
}
