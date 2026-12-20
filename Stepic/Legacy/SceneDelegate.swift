import UIKit

/// App-wide reactions to the events of the only window scene (`UIApplicationSupportsMultipleScenes` is `false`).
///
/// With a scene manifest UIKit no longer calls the app delegate's URL, user activity and quick action methods
/// and no longer sets its `window`, so `SceneDelegate` bridges them to the existing `AppDelegate` handlers.
protocol SceneLifecycleHandling: AnyObject {
    var window: UIWindow? { get set }

    /// - Parameter notificationUserInfo: The payload of the notification whose tap connected the scene.
    func handleSceneDidConnect(notificationUserInfo: [AnyHashable: Any]?)
    func handleSceneWillEnterForeground()
    func handleSceneDidBecomeActive()
    func handleSceneWillResignActive()

    func application(
        _ app: UIApplication,
        open url: URL,
        options: [UIApplication.OpenURLOptionsKey: Any]
    ) -> Bool

    func application(
        _ application: UIApplication,
        continue userActivity: NSUserActivity,
        restorationHandler: @escaping ([UIUserActivityRestoring]?) -> Void
    ) -> Bool

    func application(
        _ application: UIApplication,
        performActionFor shortcutItem: UIApplicationShortcutItem,
        completionHandler: @escaping (Bool) -> Void
    )
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    /// Created by UIKit from `UISceneStoryboardFile`.
    var window: UIWindow?

    lazy var lifecycleHandler: SceneLifecycleHandling? = UIApplication.shared.delegate as? AppDelegate

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        // Routers and third-party code still read `UIApplication.shared.delegate.window`.
        self.lifecycleHandler?.window = self.window
        self.lifecycleHandler?.handleSceneDidConnect(
            notificationUserInfo: connectionOptions.notificationResponse?.notification.request.content.userInfo
        )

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
        if self.lifecycleHandler?.window === self.window {
            self.lifecycleHandler?.window = nil
        }
    }

    func sceneWillEnterForeground(_ scene: UIScene) {
        self.lifecycleHandler?.handleSceneWillEnterForeground()
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        self.lifecycleHandler?.handleSceneDidBecomeActive()
    }

    func sceneWillResignActive(_ scene: UIScene) {
        self.lifecycleHandler?.handleSceneWillResignActive()
    }

    // MARK: Opening URLs, continuing user activities, quick actions

    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        for context in URLContexts {
            self.openURL(context.url, options: Self.makeOpenURLOptions(context.options))
        }
    }

    func scene(_ scene: UIScene, continue userActivity: NSUserActivity) {
        _ = self.lifecycleHandler?.application(
            UIApplication.shared,
            continue: userActivity,
            restorationHandler: { _ in }
        )
    }

    func windowScene(
        _ windowScene: UIWindowScene,
        performActionFor shortcutItem: UIApplicationShortcutItem,
        completionHandler: @escaping (Bool) -> Void
    ) {
        self.performShortcutItem(shortcutItem, completionHandler: completionHandler)
    }

    func openURL(_ url: URL, options: [UIApplication.OpenURLOptionsKey: Any]) {
        _ = self.lifecycleHandler?.application(UIApplication.shared, open: url, options: options)
    }

    func performShortcutItem(_ shortcutItem: UIApplicationShortcutItem, completionHandler: @escaping (Bool) -> Void) {
        guard let lifecycleHandler = self.lifecycleHandler else {
            return completionHandler(false)
        }

        lifecycleHandler.application(
            UIApplication.shared,
            performActionFor: shortcutItem,
            completionHandler: completionHandler
        )
    }

    static func makeOpenURLOptions(
        _ options: UIScene.OpenURLOptions
    ) -> [UIApplication.OpenURLOptionsKey: Any] {
        var result: [UIApplication.OpenURLOptionsKey: Any] = [.openInPlace: options.openInPlace]
        result[.sourceApplication] = options.sourceApplication
        result[.annotation] = options.annotation
        return result
    }
}
