@testable import Stepic

import Nimble
import UIKit
import XCTest

@MainActor
final class SceneWindowProviderTests: XCTestCase {
    private var overlayWindow: UIWindow?

    override func tearDown() {
        self.overlayWindow?.isHidden = true
        self.overlayWindow = nil
        super.tearDown()
    }

    func testResolvesMainWindowOfActiveSceneWithoutSource() throws {
        let sceneWindow = try self.sceneDelegateWindow()

        expect(SceneWindowProvider.mainWindow()) === sceneWindow
        expect(SceneWindowProvider.window()) === sceneWindow
        expect(SourcelessRouter().currentTabBarController) === sceneWindow.rootViewController
    }

    func testResolvesWindowOfInitiatingScreen() throws {
        let sceneWindow = try self.sceneDelegateWindow()
        let source = try self.makeScreenInOverlayWindow()

        expect(SceneWindowProvider.window(for: source)) === self.overlayWindow
        // Routing needs the scene's root, not the overlay that shows the initiating screen.
        expect(SceneWindowProvider.mainWindow(for: source)) === sceneWindow
        expect(SourcelessRouter(sceneSource: source).currentTabBarController) === sceneWindow.rootViewController
    }

    func testPrefersSceneDelegateWindowOverKeyOverlayWindow() throws {
        let sceneWindow = try self.sceneDelegateWindow()
        _ = try self.makeScreenInOverlayWindow()
        self.overlayWindow?.makeKey()
        defer { sceneWindow.makeKey() }

        expect(SceneWindowProvider.mainWindow()) === sceneWindow
    }

    func testFallsBackToActiveSceneForScreenNotOnScreen() throws {
        let sceneWindow = try self.sceneDelegateWindow()
        let source = UIViewController()
        source.loadViewIfNeeded()

        expect(SceneWindowProvider.window(for: source)) === sceneWindow
        expect(SceneWindowProvider.mainWindow(for: source)) === sceneWindow
    }

    func testReturnsNilWithoutScenes() {
        XCTAssertNil(SceneWindowProvider.mainWindow(in: []))
    }

    func testTopViewControllerComesFromSceneOfSource() throws {
        let sceneWindow = try self.sceneDelegateWindow()
        let source = try self.makeScreenInOverlayWindow()

        var expectedTopViewController = sceneWindow.rootViewController
        while let presentedViewController = expectedTopViewController?.presentedViewController {
            expectedTopViewController = presentedViewController
        }

        expect(ControllerHelper.getTopViewController(from: source)) === expectedTopViewController
    }

    func testOnboardingPresentsAuthorizationFromRootOfItsScene() throws {
        let sceneWindow = try self.sceneDelegateWindow()
        let onboardingViewController = try XCTUnwrap(
            ControllerHelper.instantiateViewController(
                identifier: "Onboarding",
                storyboardName: "Onboarding"
            ) as? UINavigationController
        )
        let onboarding = try XCTUnwrap(onboardingViewController.topViewController as? OnboardingViewController)
        _ = try self.makeScreenInOverlayWindow(rootViewController: onboardingViewController)
        onboardingViewController.view.layoutIfNeeded()

        // Onboarding is on screen in another window of the scene; authorization still needs the scene's root.
        expect(onboarding.viewIfLoaded?.window) === self.overlayWindow
        expect(onboarding.authSource) === sceneWindow.rootViewController
    }

    func testProfileContentStartsBelowNavigationBar() throws {
        let profile = NewProfileViewController(
            interactor: NewProfileInteractorStub(),
            isCurrentUserProfile: true,
            analytics: StepikAnalytics.shared
        )
        let navigationController = StyledNavigationController(rootViewController: profile)
        _ = try self.makeScreenInOverlayWindow(rootViewController: navigationController)
        navigationController.view.layoutIfNeeded()

        let navigationBar = navigationController.navigationBar
        let navigationBarBottom = navigationBar.convert(navigationBar.bounds, to: nil).maxY

        // On iOS 18 devices with Dynamic Island the bar starts about 2 points below the status bar.
        expect(profile.newProfileView?.contentInsets.top).to(beCloseTo(navigationBarBottom, within: 3))
    }

    // MARK: Helpers

    private func sceneDelegateWindow() throws -> UIWindow {
        let windowScene = try XCTUnwrap(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        )
        let sceneDelegate = try XCTUnwrap(windowScene.delegate as? SceneDelegate)
        return try XCTUnwrap(sceneDelegate.window)
    }

    private func makeScreenInOverlayWindow(
        rootViewController viewController: UIViewController = UIViewController()
    ) throws -> UIViewController {
        let windowScene = try XCTUnwrap(try self.sceneDelegateWindow().windowScene)
        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = viewController
        window.isHidden = false
        self.overlayWindow = window

        XCTAssertNotNil(viewController.view.window)
        return viewController
    }
}

private final class NewProfileInteractorStub: NewProfileInteractorProtocol {
    func doProfileRefresh(request: NewProfile.ProfileLoad.Request) {}
    func doProfileFetchUpdate(request: NewProfile.ProfileFetchUpdates.Request) {}
    func doOnlineModeReset(request: NewProfile.OnlineModeReset.Request) {}
    func doProfileShareAction(request: NewProfile.ProfileShareAction.Request) {}
    func doProfileEditAction(request: NewProfile.ProfileEditAction.Request) {}
    func doAchievementsListPresentation(request: NewProfile.AchievementsListPresentation.Request) {}
    func doCertificatesListPresentation(request: NewProfile.CertificatesListPresentation.Request) {}
    func doSubmodulesRegistration(request: NewProfile.SubmoduleRegistration.Request) {}
}
