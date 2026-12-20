//
//  SourcelessRouter.swift
//  Stepic
//
//  Created by Ostrenkiy on 14.09.2018.
//  Copyright © 2018 Alex Karpov. All rights reserved.
//

import UIKit

/// Routes without a presenting screen. The window comes from the scene of `sceneSource`
/// (the screen that starts the route), or from the active scene when there is none.
class SourcelessRouter {
    private weak var sceneSource: UIViewController?

    var window: UIWindow? {
        SceneWindowProvider.mainWindow(for: self.sceneSource)
    }

    init(sceneSource: UIViewController? = nil) {
        self.sceneSource = sceneSource
    }

    var currentTabBarController: UITabBarController? {
        self.window?.rootViewController as? UITabBarController
    }

    var currentNavigation: UINavigationController? {
        guard let tabController = self.currentTabBarController else {
            return nil
        }

        let count = tabController.viewControllers?.count ?? 0
        let index = tabController.selectedIndex

        if index < count {
            return tabController.viewControllers?[tabController.selectedIndex] as? UINavigationController
        } else {
            return tabController.viewControllers?[0] as? UINavigationController
        }
    }
}
