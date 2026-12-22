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

    func testProfileHidesCreatedCoursesUntilTheyAreKnownToExist() throws {
        let (profile, interactor) = try self.makeProfileScreen()

        // The opening and every later refresh add the block again after an empty list has removed it.
        for registrationsCount in 1...2 {
            self.display(username: "Loaded", in: profile)
            expect(interactor.createdCoursesRegistrationsCount)
                .toEventually(equal(registrationsCount), timeout: .seconds(5))
            expect(self.isCreatedCoursesBlockVisible(in: profile)) == false

            let createdCourses = try XCTUnwrap(interactor.createdCourses)
            createdCourses.presentEmptyState(sourceModule: self.installCourseList(in: createdCourses))
            expect(self.isCreatedCoursesBlockVisible(in: profile)) == false
        }
    }

    func testProfileShowsCreatedCoursesOnceTheyAreLoaded() throws {
        let (profile, interactor) = try self.makeProfileScreen()

        self.display(username: "Loaded", in: profile)
        expect(interactor.createdCoursesRegistrationsCount).toEventually(equal(1), timeout: .seconds(5))
        let createdCourses = try XCTUnwrap(interactor.createdCourses)

        let courseList = self.installCourseList(in: createdCourses)

        // A failed first load tells nothing about the courses.
        createdCourses.presentError(sourceModule: courseList)
        expect(self.isCreatedCoursesBlockVisible(in: profile)) == false

        createdCourses.presentLoadedState(sourceModule: courseList)
        expect(self.isCreatedCoursesBlockVisible(in: profile)) == true

        // A refresh keeps the block on screen.
        self.display(username: "Updated", in: profile)
        try self.expectUsername("Updated", in: profile)
        expect(interactor.createdCoursesRegistrationsCount) == 1
        expect(self.isCreatedCoursesBlockVisible(in: profile)) == true
    }

    /// A refresh replaces the course list, but the requests of the previous one go on.
    func testProfileIgnoresReplacedCreatedCoursesList() throws {
        let (profile, interactor) = try self.makeProfileScreen()

        self.display(username: "Loaded", in: profile)
        expect(interactor.createdCoursesRegistrationsCount).toEventually(equal(1), timeout: .seconds(5))
        let createdCourses = try XCTUnwrap(interactor.createdCourses)
        let viewController = try XCTUnwrap(
            profile.children.compactMap { $0 as? NewProfileCreatedCoursesViewController }.first
        )
        let replacedList = self.installCourseList(in: createdCourses)
        let currentList = self.installCourseList(in: createdCourses)

        createdCourses.presentLoadedState(sourceModule: replacedList)
        expect(self.isCreatedCoursesBlockVisible(in: profile)) == false

        createdCourses.presentLoadedState(sourceModule: currentList)
        expect(self.isCreatedCoursesBlockVisible(in: profile)) == true

        createdCourses.presentError(sourceModule: replacedList)
        expect(viewController.isPlaceholderShown) == false

        createdCourses.presentEmptyState(sourceModule: replacedList)
        expect(self.isCreatedCoursesBlockVisible(in: profile)) == true
    }

    func testProfileHidesCreatedCoursesOfPreviousAccount() throws {
        let (profile, interactor) = try self.makeProfileScreen()

        self.display(username: "First", userID: 1, in: profile)
        expect(interactor.createdCoursesRegistrationsCount).toEventually(equal(1), timeout: .seconds(5))
        let createdCourses = try XCTUnwrap(interactor.createdCourses)
        createdCourses.presentLoadedState(sourceModule: self.installCourseList(in: createdCourses))
        expect(self.isCreatedCoursesBlockVisible(in: profile)) == true

        self.display(username: "Second", userID: 2, in: profile)
        expect(interactor.createdCoursesRegistrationsCount).toEventually(equal(2), timeout: .seconds(5))
        expect(self.isCreatedCoursesBlockVisible(in: profile)) == false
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

    private func makeProfileScreen() throws -> (NewProfileViewController, NewProfileInteractorStub) {
        let interactor = NewProfileInteractorStub()
        let profile = NewProfileViewController(
            interactor: interactor,
            isCurrentUserProfile: true,
            analytics: StepikAnalytics.shared
        )
        interactor.profile = profile
        _ = try self.makeScreenInOverlayWindow(
            rootViewController: StyledNavigationController(rootViewController: profile)
        )
        return (profile, interactor)
    }

    private func expectUsername(
        _ username: String,
        in profile: NewProfileViewController,
        line: UInt = #line
    ) throws {
        let profileView = try XCTUnwrap(profile.newProfileView)
        expect(line: line, self.subview(UILabel.self, of: profileView) { $0.text == username })
            .toEventuallyNot(beNil(), timeout: .seconds(5))
    }

    /// Does what the block does after it has created a course list.
    private func installCourseList(in createdCourses: NewProfileCreatedCoursesInteractor) -> CourseListInputStub {
        let courseList = CourseListInputStub()
        createdCourses.doOnlineModeReset(request: .init(module: courseList))
        return courseList
    }

    private func isCreatedCoursesBlockVisible(in profile: NewProfileViewController) -> Bool {
        let title = NSLocalizedString("NewProfileBlockTitleCreatedCourses", comment: "")
        guard let profileView = profile.newProfileView,
              let label = self.subview(UILabel.self, of: profileView, where: { $0.text == title }) else {
            return false
        }
        return sequence(first: label as UIView, next: { $0.superview }).allSatisfy { !$0.isHidden }
    }

    /// Checks that the header rests right below the bar: neither hidden under it nor shifted down.
    private func expectHeader(
        of profile: NewProfileViewController,
        username: String,
        below navigationBar: UINavigationBar,
        line: UInt = #line
    ) throws {
        try self.expectUsername(username, in: profile, line: line)
        let profileView = try XCTUnwrap(profile.newProfileView)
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
    private func display(username: String, userID: User.IdType = 1, in profile: NewProfileViewController) {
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
            userID: userID,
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
    weak var profile: NewProfileViewController?

    private(set) var createdCoursesRegistrationsCount = 0
    private(set) var createdCourses: NewProfileCreatedCoursesInteractor?

    func doProfileRefresh(request: NewProfile.ProfileLoad.Request) {}
    func doProfileFetchUpdate(request: NewProfile.ProfileFetchUpdates.Request) {}
    func doOnlineModeReset(request: NewProfile.OnlineModeReset.Request) {}
    func doProfileShareAction(request: NewProfile.ProfileShareAction.Request) {}
    func doProfileEditAction(request: NewProfile.ProfileEditAction.Request) {}
    func doAchievementsListPresentation(request: NewProfile.AchievementsListPresentation.Request) {}
    func doCertificatesListPresentation(request: NewProfile.CertificatesListPresentation.Request) {}

    func doSubmodulesRegistration(request: NewProfile.SubmoduleRegistration.Request) {
        if let module = request.submodules[NewProfile.Submodule.createdCourses.uniqueIdentifier] {
            self.createdCoursesRegistrationsCount += 1
            self.createdCourses = module as? NewProfileCreatedCoursesInteractor
        }
    }
}

extension NewProfileInteractorStub: NewProfileCreatedCoursesOutputProtocol {
    func handleCreatedCoursesLoadedState() {
        self.profile?.displaySubmoduleLoadedState(viewModel: .init(module: .createdCourses))
    }

    func handleCreatedCoursesEmptyState() {
        self.profile?.displaySubmoduleEmptyState(viewModel: .init(module: .createdCourses))
    }
}

private final class CourseListInputStub: CourseListInputProtocol {
    var moduleIdentifier: UniqueIdentifierType?

    func setOnlineStatus() {}
    func loadAllCourses() {}
    func applyFilters(_ filters: [CourseListFilter.Filter]) {}
}
