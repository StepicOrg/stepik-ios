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
    private(set) var events: [String] = []

    func handleSceneDidConnect() { self.events.append("didConnect") }

    func handleSceneWillEnterForeground() { self.events.append("willEnterForeground") }

    func handleSceneDidBecomeActive() { self.events.append("didBecomeActive") }

    func handleSceneWillResignActive() { self.events.append("willResignActive") }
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
