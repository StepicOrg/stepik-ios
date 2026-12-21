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
            ("website", "instagram.com/stepik"),
            ("website", "https://x.com./abc"),
            ("website", "https://instagram.com./a")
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

        expect(context.output.emptyStatesCount).toEventually(equal(1))
        // Let a repeated report arrive, if there is one.
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.3))
        expect(context.output.emptyStatesCount) == 1
        expect(context.presenter.presentedIDs).to(beEmpty())
    }

    func testProfileReportsEmptyStateWhenOnlyHiddenProfilesAreCachedAndNetworkFails() {
        let hidden = self.makeSocialProfile(id: 1, provider: "twitter", url: "https://twitter.com/stepik")
        let context = self.makeInteractor(cached: [hidden], remote: nil)

        context.interactor.update(with: context.user, isCurrentUserProfile: false, isOnline: false)

        expect(context.output.emptyStatesCount).toEventually(equal(1))
        expect(context.presenter.presentedIDs).to(beEmpty())
    }

    /// The parent removes the block on the empty state, so a hidden-only cache must not trigger it
    /// before the server returns links that can be shown.
    func testProfileKeepsBlockAttachedUntilRemoteSocialProfilesAreLoaded() {
        let hidden = self.makeSocialProfile(id: 1, provider: "twitter", url: "https://twitter.com/stepik")
        let displayable = self.makeSocialProfile(id: 2, provider: "vk", url: "https://vk.com/rustepik")

        let presenter = NewProfileSocialProfilesPresenter()
        let interactor = NewProfileSocialProfilesInteractor(
            presenter: presenter,
            provider: ProviderStub(cached: [hidden], remote: [hidden, displayable])
        )
        let viewController = NewProfileSocialProfilesViewController(interactor: interactor)
        presenter.viewController = viewController

        let parent = UIViewController()
        parent.addChild(viewController)
        parent.view.addSubview(viewController.view)

        let output = OutputSpy()
        output.onEmptyState = {
            viewController.view.removeFromSuperview()
            viewController.removeFromParent()
        }
        interactor.moduleOutput = output

        let user = User(entity: User.entity, insertInto: nil)
        user.socialProfilesArray = [1, 2]
        interactor.update(with: user, isCurrentUserProfile: false, isOnline: true)

        expect(self.displayedLinks(in: viewController.view)).toEventually(equal(["https://vk.com/rustepik"]))
        expect(output.emptyStatesCount) == 0
        XCTAssertTrue(viewController.parent === parent)
        XCTAssertTrue(viewController.view.superview === parent.view)
    }

    // MARK: Helpers

    private struct InteractorContext {
        let interactor: NewProfileSocialProfilesInteractor
        let presenter: PresenterSpy
        let output: OutputSpy
        let user: User
    }

    private func makeInteractor(profiles: [SocialProfile]) -> InteractorContext {
        self.makeInteractor(cached: profiles, remote: profiles)
    }

    /// Pass `nil` as `remote` to simulate a failed request.
    private func makeInteractor(cached: [SocialProfile], remote: [SocialProfile]?) -> InteractorContext {
        let presenter = PresenterSpy()
        let output = OutputSpy()
        let interactor = NewProfileSocialProfilesInteractor(
            presenter: presenter,
            provider: ProviderStub(cached: cached, remote: remote)
        )
        interactor.moduleOutput = output

        let user = User(entity: User.entity, insertInto: nil)
        user.socialProfilesArray = cached.map(\.id)

        return InteractorContext(interactor: interactor, presenter: presenter, output: output, user: user)
    }

    private func displayedLinks(in view: UIView) -> [String] {
        if let itemView = view as? NewProfileSocialProfilesItemView {
            return [itemView.link?.absoluteString ?? ""]
        }
        return view.subviews.flatMap { self.displayedLinks(in: $0) }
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
    var onEmptyState: (() -> Void)?

    func handleEmptySocialProfilesState() {
        self.emptyStatesCount += 1
        self.onEmptyState?()
    }
}

private struct ProviderStub: NewProfileSocialProfilesProviderProtocol {
    let cached: [SocialProfile]
    let remote: [SocialProfile]?

    func fetchRemote(ids: [SocialProfile.IdType], userID: User.IdType) -> Promise<[SocialProfile]> {
        if let remote = self.remote {
            return .value(remote)
        }
        return Promise(error: NewProfileSocialProfilesProvider.Error.networkFetchFailed)
    }

    func fetchCached(ids: [SocialProfile.IdType], userID: User.IdType) -> Promise<[SocialProfile]> {
        .value(self.cached)
    }
}
