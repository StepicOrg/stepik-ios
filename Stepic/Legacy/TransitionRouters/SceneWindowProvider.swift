import UIKit

/// Finds the window a transition or presentation should use under the UIScene lifecycle.
///
/// A screen that starts a transition is resolved to its own scene. Code without such a screen
/// (deep links, notifications, quick actions) falls back to the foreground scene.
/// `nil` means that no scene has a window yet or any more: callers skip the transition instead of crashing.
enum SceneWindowProvider {
    /// The window that shows `viewController`, or the main window of the active scene when it is not on screen.
    static func window(for viewController: UIViewController? = nil) -> UIWindow? {
        viewController?.viewIfLoaded?.window ?? self.mainWindow(in: UIApplication.shared.connectedScenes)
    }

    /// The main window (the one with the app's root view controller) of the scene that shows `viewController`,
    /// or of the active scene when it is not on screen.
    static func mainWindow(for viewController: UIViewController? = nil) -> UIWindow? {
        if let windowScene = viewController?.viewIfLoaded?.window?.windowScene,
           let window = self.mainWindow(of: windowScene) {
            return window
        }

        return self.mainWindow(in: UIApplication.shared.connectedScenes)
    }

    /// The height above the navigation bar of `viewController`.
    ///
    /// Use it instead of `UIApplication.statusBarFrame`, which can be empty under the UIScene lifecycle.
    /// Once the bar is laid out, its position is the only reliable source: in landscape on iOS 26 it starts below
    /// a zero safe area inset. Before that the height is estimated from the window: the bar starts at the top safe
    /// area inset since iOS 26, and near the status bar's bottom edge on earlier versions.
    static func statusBarHeight(for viewController: UIViewController? = nil) -> CGFloat {
        let navigationController = viewController as? UINavigationController ?? viewController?.navigationController
        if let navigationController,
           !navigationController.isNavigationBarHidden,
           navigationController.navigationBar.window != nil,
           navigationController.navigationBar.frame.minY > 0 {
            return navigationController.navigationBar.frame.minY
        }

        let window = self.window(for: viewController)

        if #available(iOS 26.0, *) {
            return window?.safeAreaInsets.top ?? 0
        }

        return window?.windowScene?.statusBarManager?.statusBarFrame.height ?? 0
    }

    /// The interface orientation of the first scene in the same order as for the main window.
    ///
    /// Use it instead of `UIApplication.statusBarOrientation`, which is `.unknown` on iOS 27.
    /// It is `.unknown` only before the scene connects, for example in `didFinishLaunchingWithOptions`.
    ///
    /// `effectiveGeometry.interfaceOrientation`, which replaces the scene's property since iOS 26, lags behind it:
    /// it still has the previous value during layout on rotation on iOS 17, and when
    /// `UIDevice.orientationDidChangeNotification` arrives on iOS 26 and 27.
    static func interfaceOrientation(in scenes: Set<UIScene>) -> UIInterfaceOrientation {
        self.sortedWindowScenes(in: scenes).first?.interfaceOrientation ?? .unknown
    }

    /// The main window of the first scene in the order: foreground active, foreground inactive, background.
    static func mainWindow(in scenes: Set<UIScene>) -> UIWindow? {
        self.sortedWindowScenes(in: scenes)
            .filter { $0.activationState != .unattached }
            .lazy
            .compactMap(self.mainWindow(of:))
            .first
    }

    /// The scene delegate's window, which holds the app's root view controller.
    /// Overlay windows (for example a debugging tool) may be key, so they are only a fallback.
    static func mainWindow(of windowScene: UIWindowScene) -> UIWindow? {
        if let sceneDelegate = windowScene.delegate as? UIWindowSceneDelegate,
           let window = sceneDelegate.window.flatMap({ $0 }) {
            return window
        }

        return windowScene.keyWindow ?? windowScene.windows.first { !$0.isHidden }
    }

    private static func sortedWindowScenes(in scenes: Set<UIScene>) -> [UIWindowScene] {
        scenes
            .compactMap { $0 as? UIWindowScene }
            .sorted { self.priority(of: $0.activationState) < self.priority(of: $1.activationState) }
    }

    private static func priority(of activationState: UIScene.ActivationState) -> Int {
        switch activationState {
        case .foregroundActive:
            return 0
        case .foregroundInactive:
            return 1
        case .background:
            return 2
        case .unattached:
            return 3
        @unknown default:
            return 3
        }
    }
}
