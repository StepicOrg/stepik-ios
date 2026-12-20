@testable import Stepic

import Nimble
import PromiseKit
import UIKit
import XCTest

@MainActor
final class SceneDelegateTests: XCTestCase {
    func testAppConnectsSingleSceneWithMainWindow() throws {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        expect(scenes).to(haveCount(1))

        let sceneDelegate = try XCTUnwrap(scenes.first?.delegate as? SceneDelegate)
        expect(sceneDelegate.window?.rootViewController).to(beAKindOf(UITabBarController.self))
        expect(UIApplication.shared.supportsMultipleScenes) == false

        let appDelegate = try XCTUnwrap(UIApplication.shared.delegate as? AppDelegate)
        expect(appDelegate.window) === sceneDelegate.window
    }

    func testBridgesWindowToHandlerAndClearsItOnDisconnect() throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first)
        let handler = SceneLifecycleHandlerSpy()
        let sceneDelegate = SceneDelegate()
        sceneDelegate.window = UIWindow()
        sceneDelegate.lifecycleHandler = handler

        handler.window = sceneDelegate.window
        sceneDelegate.sceneDidDisconnect(scene)

        XCTAssertNil(handler.window)
    }

    func testForwardsExternalInputsOnce() throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first)
        let handler = SceneLifecycleHandlerSpy()
        let sceneDelegate = SceneDelegate()
        sceneDelegate.lifecycleHandler = handler

        let url = try XCTUnwrap(URL(string: "stepic://stepik.org/course/1"))
        sceneDelegate.openURL(url, options: [.sourceApplication: "com.apple.mobilesafari"])
        sceneDelegate.scene(scene, continue: NSUserActivity(activityType: NSUserActivityTypeBrowsingWeb))

        var shortcutResult: Bool?
        sceneDelegate.performShortcutItem(
            UIApplicationShortcutItem(type: "shortcut", localizedTitle: "Shortcut"),
            completionHandler: { shortcutResult = $0 }
        )

        expect(handler.events) == ["openURL", "continueUserActivity", "performShortcut"]
        expect(handler.openedURLs) == [url]
        expect(handler.openedURLSourceApplications) == ["com.apple.mobilesafari"]
        expect(shortcutResult) == true
    }

    func testShortcutCompletesWithFalseWithoutHandler() {
        let sceneDelegate = SceneDelegate()
        sceneDelegate.lifecycleHandler = nil

        var shortcutResult: Bool?
        sceneDelegate.performShortcutItem(
            UIApplicationShortcutItem(type: "shortcut", localizedTitle: "Shortcut"),
            completionHandler: { shortcutResult = $0 }
        )

        expect(shortcutResult) == false
    }

    func testForwardsEachSceneEventOnce() throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first)
        let handler = SceneLifecycleHandlerSpy()
        let sceneDelegate = SceneDelegate()
        sceneDelegate.lifecycleHandler = handler

        sceneDelegate.sceneWillEnterForeground(scene)
        sceneDelegate.sceneDidBecomeActive(scene)
        sceneDelegate.sceneWillResignActive(scene)

        expect(handler.events) == ["willEnterForeground", "didBecomeActive", "willResignActive"]
    }

    func testRenewsDeviceTokenOnlyWhenReturningToForeground() {
        let registrationService = NotificationsRegistrationServiceSpy()
        let appDelegate = AppDelegate()
        appDelegate.notificationsRegistrationService = registrationService

        appDelegate.handleSceneWillEnterForeground()
        expect(registrationService.renewDeviceTokenCallsCount) == 0

        appDelegate.handleSceneWillEnterForeground()
        expect(registrationService.renewDeviceTokenCallsCount) == 1
    }
}

private final class SceneLifecycleHandlerSpy: SceneLifecycleHandling {
    var window: UIWindow?

    private(set) var events: [String] = []
    private(set) var openedURLs: [URL] = []
    private(set) var openedURLSourceApplications: [String?] = []

    func handleSceneDidConnect(notificationUserInfo: [AnyHashable: Any]?) { self.events.append("didConnect") }

    func handleSceneWillEnterForeground() { self.events.append("willEnterForeground") }

    func handleSceneDidBecomeActive() { self.events.append("didBecomeActive") }

    func handleSceneWillResignActive() { self.events.append("willResignActive") }

    func application(_ app: UIApplication, open url: URL, options: [UIApplication.OpenURLOptionsKey: Any]) -> Bool {
        self.events.append("openURL")
        self.openedURLs.append(url)
        self.openedURLSourceApplications.append(options[.sourceApplication] as? String)
        return true
    }

    func application(
        _ application: UIApplication,
        continue userActivity: NSUserActivity,
        restorationHandler: @escaping ([UIUserActivityRestoring]?) -> Void
    ) -> Bool {
        self.events.append("continueUserActivity")
        return true
    }

    func application(
        _ application: UIApplication,
        performActionFor shortcutItem: UIApplicationShortcutItem,
        completionHandler: @escaping (Bool) -> Void
    ) {
        self.events.append("performShortcut")
        completionHandler(true)
    }
}

private final class NotificationsRegistrationServiceSpy: NotificationsRegistrationServiceProtocol {
    weak var delegate: NotificationsRegistrationServiceDelegate?
    var presenter: NotificationsRegistrationPresentationServiceProtocol?

    private(set) var renewDeviceTokenCallsCount = 0

    func renewDeviceToken() { self.renewDeviceTokenCallsCount += 1 }

    func registerForRemoteNotifications() {}

    func handleDeviceToken(_ deviceToken: Data) {}

    func handleRegistrationError(_ error: Error) {}

    func registerDevice(_ registrationToken: String, forceCreation: Bool) {}

    func unregisterForRemoteNotifications() -> Guarantee<Void> { .value(()) }
}
