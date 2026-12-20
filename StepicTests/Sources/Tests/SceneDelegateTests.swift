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

        // Routers use the scene's window, so the app delegate must not keep a second reference to it.
        let appDelegate = try XCTUnwrap(UIApplication.shared.delegate as? AppDelegate)
        expect(appDelegate.responds(to: #selector(getter: UIApplicationDelegate.window))) == false

        // The root has appeared and the scene is active, so external inputs are delivered at once.
        expect(appDelegate.externalInputGate.isReady) == true
    }

    func testDeliversExternalInputsOnceAfterInterfaceIsReady() throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first)
        let handler = SceneLifecycleHandlerSpy()
        let sceneDelegate = SceneDelegate()
        sceneDelegate.lifecycleHandler = handler

        let url = try XCTUnwrap(URL(string: "stepic://stepik.org/course/1"))
        let webpageURL = try XCTUnwrap(URL(string: "https://stepik.org/course/2"))
        let userActivity = NSUserActivity(activityType: NSUserActivityTypeBrowsingWeb)
        userActivity.webpageURL = webpageURL

        var shortcutResults: [Bool] = []
        let shortcutItem = UIApplicationShortcutItem(type: "shortcut", localizedTitle: "Shortcut")

        // Cold launch or background: the same inputs may arrive twice before the interface is ready.
        for _ in 0..<2 {
            sceneDelegate.openURL(url, options: [.sourceApplication: "com.apple.mobilesafari"])
            sceneDelegate.scene(scene, continue: userActivity)
            sceneDelegate.performShortcutItem(shortcutItem, completionHandler: { shortcutResults.append($0) })
        }
        expect(handler.inputHandler.events).to(beEmpty())
        expect(shortcutResults) == [false]

        handler.externalInputGate.rootDidAppear()
        expect(handler.inputHandler.events).to(beEmpty())

        sceneDelegate.sceneDidBecomeActive(scene)
        expect(handler.events) == ["didBecomeActive"]
        expect(handler.inputHandler.events) == ["openURL", "continueUserActivity", "performShortcut"]
        expect(handler.inputHandler.openedURLs) == [url]
        expect(handler.inputHandler.openedURLSourceApplications) == ["com.apple.mobilesafari"]
        expect(handler.inputHandler.continuedURLs) == [webpageURL]
        expect(shortcutResults) == [false, true]

        // Open app: delivered at once.
        sceneDelegate.openURL(url, options: [:])
        expect(handler.inputHandler.openedURLs) == [url, url]

        // Background: waits for reactivation.
        sceneDelegate.sceneWillResignActive(scene)
        sceneDelegate.scene(scene, continue: userActivity)
        expect(handler.inputHandler.continuedURLs) == [webpageURL]

        sceneDelegate.sceneDidBecomeActive(scene)
        expect(handler.inputHandler.continuedURLs) == [webpageURL, webpageURL]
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

@MainActor
private final class SceneLifecycleHandlerSpy: SceneLifecycleHandling {
    let externalInputGate = ExternalInputGate()
    let inputHandler = ExternalInputHandlerSpy()
    var externalInputHandler: ExternalInputHandling { self.inputHandler }

    private(set) var events: [String] = []

    func handleSceneDidConnect(notificationUserInfo: [AnyHashable: Any]?) { self.events.append("didConnect") }

    func handleSceneWillEnterForeground() { self.events.append("willEnterForeground") }

    func handleSceneDidBecomeActive() { self.events.append("didBecomeActive") }

    func handleSceneWillResignActive() { self.events.append("willResignActive") }
}

private final class ExternalInputHandlerSpy: ExternalInputHandling {
    private(set) var events: [String] = []
    private(set) var openedURLs: [URL] = []
    private(set) var openedURLSourceApplications: [String?] = []
    private(set) var continuedURLs: [URL?] = []

    func openURL(_ url: URL, options: [UIApplication.OpenURLOptionsKey: Any]) -> Bool {
        self.events.append("openURL")
        self.openedURLs.append(url)
        self.openedURLSourceApplications.append(options[.sourceApplication] as? String)
        return true
    }

    func continueUserActivity(_ userActivity: NSUserActivity) -> Bool {
        self.events.append("continueUserActivity")
        self.continuedURLs.append(userActivity.webpageURL)
        return true
    }

    func performShortcutItem(_ shortcutItem: UIApplicationShortcutItem) -> Bool {
        self.events.append("performShortcut")
        return true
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
