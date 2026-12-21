@testable import Stepic

import Nimble
import PromiseKit
import UIKit
import XCTest

@MainActor
final class SocialNetworksVisibilityTests: XCTestCase {
    // MARK: Authorization

    func testOffersOnlySupportedSignInProviders() {
        expect(SocialProvider.allCases) == [.apple, .vk, .google, .gitHub]

        for provider in SocialProvider.allCases {
            expect(provider.info.image).toNot(beNil(), description: provider.name)
        }
    }

    func testBuildsWebSignInURL() throws {
        let clientID = try XCTUnwrap(StepikApplicationsInfo.social?.clientId)

        expect(SocialProvider.gitHub.info.registerURL?.absoluteString) == "https://stepik.org/accounts/github/login"
            + "?next=%2Foauth2%2Fauthorize%2F%3Fclient_id%3D\(clientID)%26response_type%3Dcode"
    }

    func testShowsEverySignInProviderInGrid() throws {
        let storyboard = UIStoryboard(name: "Auth", bundle: nil)
        let viewController = try XCTUnwrap(
            storyboard.instantiateViewController(withIdentifier: "SocialAuth") as? SocialAuthViewController
        )
        viewController.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        viewController.moreButtonClick(self)
        viewController.view.layoutIfNeeded()

        let collectionView = try XCTUnwrap(viewController.collectionView)
        expect(collectionView.numberOfItems(inSection: 0)) == 3
        expect(collectionView.numberOfItems(inSection: 1)) == 1

        let layout = collectionView.collectionViewLayout
        let appleFrame = try XCTUnwrap(layout.layoutAttributesForItem(at: IndexPath(item: 0, section: 0))).frame
        let gitHubFrame = try XCTUnwrap(layout.layoutAttributesForItem(at: IndexPath(item: 0, section: 1))).frame
        expect(gitHubFrame.minX) == appleFrame.minX
        expect(gitHubFrame.minY) > appleFrame.maxY
        expect(gitHubFrame.maxY) <= collectionView.bounds.maxY
    }

    // MARK: About

    func testAboutScreenLinksOnlyToVK() {
        expect(StepikSocialNetwork.allCases) == [.vk]
        XCTAssertNotNil(StepikSocialNetwork.vk.icon)
    }

    // MARK: Profile

    func testMatchesHiddenSocialNetworks() {
        let hidden = [
            ("twitter", ""),
            ("Facebook", "https://example.com"),
            ("instagram", "https://instagram.com/stepik"),
            ("website", "https://x.com/stepik"),
            ("website", "https://mobile.twitter.com/stepik"),
            ("website", "http://WWW.Facebook.com/stepik"),
            ("website", "instagram.com/stepik")
        ]
        for (provider, urlString) in hidden {
            expect(HiddenSocialNetwork.matches(provider: provider, urlString: urlString))
                .to(beTrue(), description: "\(provider) \(urlString)")
        }

        let displayable = [
            ("vk", "https://vk.com/rustepik"),
            ("github", "https://github.com/StepicOrg"),
            ("telegram", "https://t.me/stepik"),
            ("website", "https://netflix.com"),
            ("website", "https://stepik.org/?from=twitter.com"),
            ("website", "")
        ]
        for (provider, urlString) in displayable {
            expect(HiddenSocialNetwork.matches(provider: provider, urlString: urlString))
                .to(beFalse(), description: "\(provider) \(urlString)")
        }
    }

    func testProfileShowsOnlyDisplayableSocialProfiles() {
        let context = self.makeInteractor(profiles: [
            self.makeSocialProfile(id: 1, provider: "twitter", url: "https://twitter.com/stepik"),
            self.makeSocialProfile(id: 2, provider: "vk", url: "https://vk.com/rustepik")
        ])

        context.interactor.update(with: context.user, isCurrentUserProfile: false, isOnline: true)

        expect(context.presenter.presentedIDs).toEventually(equal([[2], [2]]))
        expect(context.output.emptyStatesCount) == 0
    }

    func testProfileReportsEmptyStateWhenAllSocialProfilesAreHidden() {
        let context = self.makeInteractor(profiles: [
            self.makeSocialProfile(id: 1, provider: "facebook", url: "https://facebook.com/stepik"),
            self.makeSocialProfile(id: 2, provider: "website", url: "https://x.com/stepik")
        ])

        context.interactor.update(with: context.user, isCurrentUserProfile: false, isOnline: true)

        expect(context.output.emptyStatesCount).toEventually(equal(2))
        expect(context.presenter.presentedIDs).to(beEmpty())
    }

    // MARK: Helpers

    private struct InteractorContext {
        let interactor: NewProfileSocialProfilesInteractor
        let presenter: PresenterSpy
        let output: OutputSpy
        let user: User
    }

    private func makeInteractor(profiles: [SocialProfile]) -> InteractorContext {
        let presenter = PresenterSpy()
        let output = OutputSpy()
        let interactor = NewProfileSocialProfilesInteractor(
            presenter: presenter,
            provider: ProviderStub(profiles: profiles)
        )
        interactor.moduleOutput = output

        let user = User(entity: User.entity, insertInto: nil)
        user.socialProfilesArray = profiles.map(\.id)

        return InteractorContext(interactor: interactor, presenter: presenter, output: output, user: user)
    }

    private func makeSocialProfile(id: Int, provider: String, url: String) -> SocialProfile {
        let profile = SocialProfile(entity: SocialProfile.entity, insertInto: nil)
        profile.id = id
        profile.providerString = provider
        profile.urlString = url
        return profile
    }
}

private final class PresenterSpy: NewProfileSocialProfilesPresenterProtocol {
    private(set) var presentedIDs = [[Int]]()

    func presentSocialProfiles(response: NewProfileSocialProfiles.SocialProfilesLoad.Response) {
        if case .success(let profiles) = response.result {
            self.presentedIDs.append(profiles.map(\.id))
        }
    }
}

private final class OutputSpy: NewProfileSocialProfilesOutputProtocol {
    private(set) var emptyStatesCount = 0

    func handleEmptySocialProfilesState() {
        self.emptyStatesCount += 1
    }
}

private struct ProviderStub: NewProfileSocialProfilesProviderProtocol {
    let profiles: [SocialProfile]

    func fetchRemote(ids: [SocialProfile.IdType], userID: User.IdType) -> Promise<[SocialProfile]> {
        .value(self.profiles)
    }

    func fetchCached(ids: [SocialProfile.IdType], userID: User.IdType) -> Promise<[SocialProfile]> {
        .value(self.profiles)
    }
}
