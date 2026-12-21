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

    func testLoadedProfileHeaderStaysBelowNavigationBar() throws {
        let profile = NewProfileViewController(
            interactor: NewProfileInteractorStub(),
            isCurrentUserProfile: true,
            analytics: StepikAnalytics.shared
        )
        let navigationController = StyledNavigationController(rootViewController: profile)
        // As in the app: the order of layout callbacks on rotation depends on the tab bar controller.
        let tabBarController = UITabBarController()
        tabBarController.viewControllers = [navigationController]
        _ = try self.makeScreenInOverlayWindow(rootViewController: tabBarController)

        self.display(username: "Loaded", in: profile)
        try self.expectHeader(of: profile, username: "Loaded", below: navigationController.navigationBar)

        self.display(username: "Updated", in: profile)
        try self.expectHeader(of: profile, username: "Updated", below: navigationController.navigationBar)

        try self.rotate(to: .landscapeRight)
        try self.expectHeader(of: profile, username: "Updated", below: navigationController.navigationBar)

        try self.rotate(to: .portrait)
        try self.expectHeader(of: profile, username: "Updated", below: navigationController.navigationBar)
    }

    func testInterfaceOrientationIsUnknownWithoutScenes() {
        expect(SceneWindowProvider.interfaceOrientation(in: [])) == .unknown
    }

    func testInterfaceOrientationIsCurrentDuringRotation() throws {
        let screen = OrientationRecordingViewController()
        // As in the app: the order of layout callbacks on rotation depends on the tab bar controller.
        let tabBarController = UITabBarController()
        tabBarController.viewControllers = [UINavigationController(rootViewController: screen)]
        _ = try self.makeScreenInOverlayWindow(rootViewController: tabBarController)
        try self.rotate(to: .portrait)
        expect(DeviceInfo.current.orientation.interface) == .portrait

        for (mask, orientation) in [
            (UIInterfaceOrientationMask.landscapeRight, UIInterfaceOrientation.landscapeRight),
            (.portrait, .portrait)
        ] {
            screen.reset()
            try self.rotate(to: mask)

            expect(DeviceInfo.current.orientation.interface) == orientation
            // The screens choose their layout in these callbacks, so a previous orientation breaks it.
            expect(screen.layoutOrientations).toNot(beEmpty())
            expect(screen.layoutOrientations).to(allPass(equal(orientation)))
            expect(screen.transitionOrientations) == [orientation]
        }
    }

    // MARK: Helpers

    /// Checks that the header rests right below the bar: neither hidden under it nor shifted down.
    private func expectHeader(
        of profile: NewProfileViewController,
        username: String,
        below navigationBar: UINavigationBar,
        line: UInt = #line
    ) throws {
        let profileView = try XCTUnwrap(profile.newProfileView)
        expect(line: line, self.subview(UILabel.self, of: profileView) { $0.text == username })
            .toEventuallyNot(beNil(), timeout: .seconds(5))
        profileView.layoutIfNeeded()

        let label = try XCTUnwrap(self.subview(UILabel.self, of: profileView) { $0.text == username })
        let avatar = try XCTUnwrap(self.subview(AvatarImageView.self, of: profileView))
        let header = try XCTUnwrap(self.subview(NewProfileHeaderView.self, of: profileView))
        let barBottom = navigationBar.convert(navigationBar.bounds, to: nil).maxY

        expect(line: line, label.convert(label.bounds, to: nil).minY) >= barBottom
        expect(line: line, avatar.convert(avatar.bounds, to: nil).minY) >= barBottom
        expect(line: line, header.convert(header.bounds, to: nil).minY).to(beCloseTo(barBottom, within: 0.5))
    }

    private func subview<View: UIView>(
        _ type: View.Type,
        of view: UIView,
        where predicate: (View) -> Bool = { _ in true }
    ) -> View? {
        if let view = view as? View, predicate(view) {
            return view
        }

        for subview in view.subviews {
            if let match = self.subview(type, of: subview, where: predicate) {
                return match
            }
        }

        return nil
    }

    private func rotate(to orientation: UIInterfaceOrientationMask) throws {
        let window = try XCTUnwrap(self.overlayWindow)
        let windowScene = try XCTUnwrap(window.windowScene)
        window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        windowScene.requestGeometryUpdate(.iOS(interfaceOrientations: orientation)) { error in
            XCTFail("Rotation failed: \(error)")
        }

        let isLandscape = orientation != .portrait
        expect(window.bounds.width > window.bounds.height).toEventually(equal(isLandscape), timeout: .seconds(5))
        expect(window.rootViewController?.transitionCoordinator).toEventually(beNil(), timeout: .seconds(5))
    }

    /// Delivers a loaded profile without a cover.
    private func display(username: String, in profile: NewProfileViewController) {
        let data = NewProfileViewModel(
            headerViewModel: NewProfileHeaderViewModel(
                avatarURL: nil,
                coverURL: nil,
                username: username,
                shortBio: "",
                reputationCount: 1,
                knowledgeCount: 1,
                issuedCertificatesCount: 0,
                createdCoursesCount: 0,
                isOrganization: false
            ),
            userID: 1,
            userDetails: "",
            isCurrentUserProfile: true,
            socialProfilesCount: 0
        )
        profile.displayProfile(viewModel: .init(state: .result(data: data)))
    }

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

/// Records the interface orientation that a screen reads while it rotates.
private final class OrientationRecordingViewController: UIViewController {
    private(set) var layoutOrientations: [UIInterfaceOrientation] = []
    private(set) var transitionOrientations: [UIInterfaceOrientation] = []

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        self.layoutOrientations.append(DeviceInfo.current.orientation.interface)
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)

        coordinator.animate(
            alongsideTransition: { _ in
                self.transitionOrientations.append(DeviceInfo.current.orientation.interface)
            }
        )
    }

    func reset() {
        self.layoutOrientations = []
        self.transitionOrientations = []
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
