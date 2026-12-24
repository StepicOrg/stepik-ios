@testable import Stepic

import Nimble
import UIKit
import XCTest

@MainActor
final class StyledTabBarViewControllerTests: XCTestCase {
    private var window: UIWindow?

    override func tearDown() {
        self.window?.isHidden = true
        self.window?.rootViewController = nil
        self.window = nil
        super.tearDown()
    }

    /// An opaque vertical tab bar, as on iPhone Duo, starts at the top and left no height for the screens.
    func testScreensFillSpaceOutsideTabBar() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "iPhone only")

        let tabBarController = try self.showTabs()
        let catalog = try self.catalog(in: tabBarController)

        expect(catalog.view.window).toEventuallyNot(beNil(), timeout: .seconds(5))
        tabBarController.view.layoutIfNeeded()

        let frame = catalog.view.convert(catalog.view.bounds, to: nil)
        let tabBar = tabBarController.tabBar
        let isTabBarAtBottom = tabBar.bounds.width > tabBar.bounds.height
            && tabBar.convert(tabBar.bounds, to: nil).minY > 0
        let bottom = isTabBarAtBottom
            ? tabBar.convert(tabBar.bounds, to: nil).minY
            : tabBarController.view.bounds.height

        expect(frame.minY) == 0
        expect(frame.maxY).to(beCloseTo(bottom, within: 1))
    }

    func testCatalogReceivesTouches() throws {
        let tabBarController = try self.showTabs()
        let catalog = try self.catalog(in: tabBarController)

        expect(catalog.view.window).toEventuallyNot(beNil(), timeout: .seconds(5))
        tabBarController.view.layoutIfNeeded()

        let window = try XCTUnwrap(self.window)
        let view = window.hitTest(CGPoint(x: window.bounds.width / 3, y: window.bounds.midY), with: nil)
        expect(view?.isDescendant(of: catalog.view)) == true
    }

    // MARK: Helpers

    private func showTabs() throws -> StyledTabBarViewController {
        let windowScene = try XCTUnwrap(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        )
        let tabBarController = StyledTabBarViewController()
        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = tabBarController
        window.makeKeyAndVisible()
        self.window = window
        return tabBarController
    }

    private func catalog(in tabBarController: UITabBarController) throws -> UIViewController {
        let index = try XCTUnwrap(
            tabBarController.viewControllers?.firstIndex {
                ($0 as? UINavigationController)?.viewControllers.first is ExploreViewController
            }
        )
        tabBarController.selectedIndex = index
        return try XCTUnwrap((tabBarController.selectedViewController as? UINavigationController)?.topViewController)
    }
}
