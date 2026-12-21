import UIKit

/// App-wide reactions to the events of the only window scene (`UIApplicationSupportsMultipleScenes` is `false`).
///
/// The app delegate has no window: routers use the scene's window through `SceneWindowProvider`.
@MainActor
protocol SceneLifecycleHandling: AnyObject {
    /// Delays navigation from external inputs until the scene's interface is ready.
    var externalInputGate: ExternalInputGate { get }
    /// Handles URLs, user activities and quick actions that UIKit delivers to the scene delegate.
    var externalInputHandler: ExternalInputHandling { get }

    /// - Parameter notificationUserInfo: The payload of the notification whose tap connected the scene.
    func handleSceneDidConnect(notificationUserInfo: [AnyHashable: Any]?)
    func handleSceneWillEnterForeground()
    func handleSceneDidBecomeActive()
    func handleSceneWillResignActive()
}

/// Receives the scene's lifecycle events and its external inputs.
///
/// Inputs that launch the app come in the connection options, the others in the scene's input callbacks.
/// Each one goes through `ExternalInputGate`, so it is handled once, after the root has appeared
/// and while the scene is active. Notification taps are routed by `UserNotificationsCenterDelegate`
/// through the same gate.
final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    /// Created by UIKit from `UISceneStoryboardFile`.
    var window: UIWindow?

    lazy var lifecycleHandler: SceneLifecycleHandling? = UIApplication.shared.delegate as? AppDelegate

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        self.lifecycleHandler?.handleSceneDidConnect(
            notificationUserInfo: connectionOptions.notificationResponse?.notification.request.content.userInfo
        )
        self.observeRootAppearance()

        // Inputs that launched the app arrive here instead of the scene's input callbacks.
        self.scene(scene, openURLContexts: connectionOptions.urlContexts)
        for userActivity in connectionOptions.userActivities {
            self.scene(scene, continue: userActivity)
        }
        if let shortcutItem = connectionOptions.shortcutItem {
            self.performShortcutItem(shortcutItem, completionHandler: { _ in })
        }
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        self.lifecycleHandler?.externalInputGate.sceneDidDisconnect()
    }

    func sceneWillEnterForeground(_ scene: UIScene) {
        self.lifecycleHandler?.handleSceneWillEnterForeground()
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        self.lifecycleHandler?.handleSceneDidBecomeActive()
        self.lifecycleHandler?.externalInputGate.sceneDidBecomeActive()
    }

    func sceneWillResignActive(_ scene: UIScene) {
        self.lifecycleHandler?.externalInputGate.sceneWillResignActive()
        self.lifecycleHandler?.handleSceneWillResignActive()
    }

    // MARK: Opening URLs, continuing user activities, quick actions

    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        for context in URLContexts {
            self.openURL(context.url, options: Self.makeOpenURLOptions(context.options))
        }
    }

    func scene(_ scene: UIScene, continue userActivity: NSUserActivity) {
        guard let lifecycleHandler = self.lifecycleHandler else {
            return
        }

        let key = userActivity.webpageURL.map(ExternalInputGate.Key.url)
        lifecycleHandler.externalInputGate.enqueue(key: key) { [weak lifecycleHandler] in
            lifecycleHandler?.externalInputHandler.continueUserActivity(userActivity)
        }
    }

    func windowScene(
        _ windowScene: UIWindowScene,
        performActionFor shortcutItem: UIApplicationShortcutItem,
        completionHandler: @escaping (Bool) -> Void
    ) {
        self.performShortcutItem(shortcutItem, completionHandler: completionHandler)
    }

    func openURL(_ url: URL, options: [UIApplication.OpenURLOptionsKey: Any]) {
        guard let lifecycleHandler = self.lifecycleHandler else {
            return
        }

        if lifecycleHandler.externalInputHandler.isAuthorizationCallback(url) {
            lifecycleHandler.externalInputHandler.openURL(url, options: options)
            return
        }

        lifecycleHandler.externalInputGate.enqueue(key: .url(url)) { [weak lifecycleHandler] in
            lifecycleHandler?.externalInputHandler.openURL(url, options: options)
        }
    }

    /// `completionHandler` is called when the quick action is handled, or with `false` when it is dropped.
    func performShortcutItem(_ shortcutItem: UIApplicationShortcutItem, completionHandler: @escaping (Bool) -> Void) {
        guard let lifecycleHandler = self.lifecycleHandler else {
            return completionHandler(false)
        }

        let isEnqueued = lifecycleHandler.externalInputGate.enqueue(
            key: .shortcutItem(type: shortcutItem.type)
        ) { [weak lifecycleHandler] in
            completionHandler(lifecycleHandler?.externalInputHandler.performShortcutItem(shortcutItem) ?? false)
        }

        // The same quick action is already waiting.
        if !isEnqueued {
            completionHandler(false)
        }
    }

    static func makeOpenURLOptions(
        _ options: UIScene.OpenURLOptions
    ) -> [UIApplication.OpenURLOptionsKey: Any] {
        var result: [UIApplication.OpenURLOptionsKey: Any] = [.openInPlace: options.openInPlace]
        result[.sourceApplication] = options.sourceApplication
        result[.annotation] = options.annotation
        return result
    }

    // MARK: Private API

    /// External inputs wait for the first appearance of the root, which on the first launch presents
    /// the onboarding. A root of another type (none is expected) does not delay them.
    private func observeRootAppearance() {
        guard let gate = self.lifecycleHandler?.externalInputGate else {
            return
        }

        if let tabBarController = self.window?.rootViewController as? StyledTabBarViewController {
            tabBarController.didAppearHandler = { [weak gate] in
                gate?.rootDidAppear()
            }
        } else {
            gate.rootDidAppear()
        }
    }
}
