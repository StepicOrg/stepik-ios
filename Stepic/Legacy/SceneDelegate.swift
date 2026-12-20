import UIKit

/// App-wide reactions to the events of the only window scene (`UIApplicationSupportsMultipleScenes` is `false`).
protocol SceneLifecycleHandling: AnyObject {
    func handleSceneDidConnect()
    func handleSceneWillEnterForeground()
    func handleSceneDidBecomeActive()
    func handleSceneWillResignActive()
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
        self.lifecycleHandler?.handleSceneDidConnect()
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
}
