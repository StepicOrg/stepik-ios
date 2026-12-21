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

    /// The height above the navigation bar in the window that shows `viewController`.
    ///
    /// Use it instead of `UIApplication.statusBarFrame`, which can be empty under the UIScene lifecycle.
    /// Since iOS 26 the navigation bar starts at the top safe area inset. Before that it starts at the status bar's
    /// bottom edge, or up to 3 points below it on iOS 18 devices with Dynamic Island.
    static func statusBarHeight(for viewController: UIViewController? = nil) -> CGFloat {
        let window = self.window(for: viewController)

        if #available(iOS 26.0, *) {
            return window?.safeAreaInsets.top ?? 0
        }

        return window?.windowScene?.statusBarManager?.statusBarFrame.height ?? 0
    }

    /// The main window of the first scene in the order: foreground active, foreground inactive, background.
    static func mainWindow(in scenes: Set<UIScene>) -> UIWindow? {
        scenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState != .unattached }
            .sorted { self.priority(of: $0.activationState) < self.priority(of: $1.activationState) }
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
