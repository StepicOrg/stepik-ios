@testable import Stepic

import Nimble
import UIKit
import XCTest

/// Shows a screen with a search bar inside the hierarchy of the app and works with it as a user does.
@MainActor
final class SearchScreenHost {
    enum Presentation {
        /// The screen is pushed in a tab, on top of another screen.
        case tab
        /// The screen is pushed in a tab after a screen that hides the tabs, such as a lesson.
        case tabWithHiddenTabs
        /// The screen is the root of a modal navigation controller.
        case modal
    }

    let window: UIWindow
    let screen: UIViewController

    init(screen: UIViewController, presentation: Presentation) throws {
        self.screen = screen

        let tabBarController = UITabBarController()
        tabBarController.viewControllers = ["Home", "Catalog", "Profile", "Notifications"].map { title in
            let navigationController = StyledNavigationController(rootViewController: UIViewController())
            navigationController.tabBarItem = UITabBarItem(title: title, image: nil, tag: 0)
            return navigationController
        }
        tabBarController.selectedIndex = 1

        let windowScene = try XCTUnwrap(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        )
        self.window = UIWindow(windowScene: windowScene)
        self.window.rootViewController = tabBarController
        self.window.makeKeyAndVisible()

        let navigationController = try XCTUnwrap(tabBarController.selectedViewController as? UINavigationController)
        switch presentation {
        case .tab:
            navigationController.pushViewController(screen, animated: false)
        case .tabWithHiddenTabs:
            let lesson = UIViewController()
            lesson.hidesBottomBarWhenPushed = true
            navigationController.pushViewController(lesson, animated: false)
            navigationController.pushViewController(screen, animated: false)
        case .modal:
            tabBarController.present(StyledNavigationController(rootViewController: screen), animated: false)
        }

        expect(screen.viewIfLoaded?.window).toEventuallyNot(beNil(), timeout: .seconds(5))
        self.waitForLateCallbacks()
    }

    func close() {
        self.window.endEditing(true)
        self.window.rootViewController?.dismiss(animated: false)
        self.window.isHidden = true
        self.window.rootViewController = nil
    }

    // MARK: Search bar

    func searchBar() throws -> UISearchBar {
        try XCTUnwrap(self.searchBars().first)
    }

    func searchBars() -> [UISearchBar] {
        self.subviews(of: self.window).compactMap { $0 as? UISearchBar }
    }

    func isFocused() throws -> Bool {
        try self.searchBar().searchTextField.isFirstResponder
    }

    func enter(_ text: String) throws {
        let searchBar = try self.searchBar()
        if !searchBar.searchTextField.isFirstResponder {
            expect(searchBar.becomeFirstResponder()) == true
        }
        searchBar.searchTextField.insertText(text)
    }

    func submit() throws {
        let searchBar = try self.searchBar()
        searchBar.delegate?.searchBarSearchButtonClicked?(searchBar)
    }

    /// Taps the button itself: the system calls different delegate methods for it on iPad and iPhone.
    func tapClearButton() throws {
        let clearButton = try self.searchBar().searchTextField.value(forKey: "clearButton") as? UIButton
        try XCTUnwrap(clearButton).sendActions(for: .touchUpInside)
    }

    // MARK: Cancel button

    /// The cancel button is the only system item with an action next to the search bar.
    func cancelItem() -> UIBarButtonItem? {
        self.subviews(of: self.window)
            .compactMap { ($0 as? UINavigationBar)?.topItem }
            .flatMap { $0.rightBarButtonItems ?? [] }
            .first { $0.value(forKey: "systemItem") as? Int == UIBarButtonItem.SystemItem.cancel.rawValue }
    }

    func isCancelButtonVisible() -> Bool {
        self.cancelItem() != nil
    }

    func cancel() throws {
        let item = try XCTUnwrap(self.cancelItem())
        UIApplication.shared.sendAction(try XCTUnwrap(item.action), to: item.target, from: item, for: nil)
    }

    // MARK: Layout

    func frame(of view: UIView) -> CGRect {
        view.convert(view.bounds, to: nil)
    }

    func searchFieldFrame() throws -> CGRect {
        self.frame(of: try self.searchBar().searchTextField)
    }

    /// The tabs above the content have no public frame.
    func tabsFrames() -> [CGRect] {
        self.subviews(of: self.window)
            .filter { String(describing: type(of: $0)).contains("FloatingTabBarItemView") }
            .map(self.frame(of:))
    }

    func expectSearchFieldOutsideTabs(line: UInt = #line) throws {
        expect(line: line, self.tabsFrames()).toEventuallyNot(beEmpty(), timeout: .seconds(5))
        let searchField = try self.searchBar().searchTextField
        expect(line: line, self.tabsFrames().filter { $0.intersects(self.frame(of: searchField)) })
            .toEventually(beEmpty(), timeout: .seconds(2))
        expect(line: line, self.window.bounds.contains(self.frame(of: searchField))) == true
        expect(line: line, self.frame(of: searchField).width) > 200
    }

    /// The search field and all visible buttons of the navigation bars take different places and can be tapped.
    func expectBarItemsDoNotOverlap(line: UInt = #line) throws {
        // `UIBarButtonItem` has no public access to its view.
        let items = self.subviews(of: self.window)
            .compactMap { ($0 as? UINavigationBar)?.topItem }
            .flatMap { ($0.leftBarButtonItems ?? []) + ($0.rightBarButtonItems ?? []) }
        let itemsFrames = {
            items.compactMap { $0.value(forKey: "view") as? UIView }
                .filter { $0.window != nil }
                .map(self.frame(of:))
        }
        expect(line: line, itemsFrames().count).toEventually(equal(items.count), timeout: .seconds(2))
        let overlaps = {
            let frames = itemsFrames() + [(try? self.searchFieldFrame()) ?? .null]
            return frames.indices.flatMap { first in
                frames.indices.filter { $0 > first && frames[first].intersects(frames[$0]) }.map { frames[$0] }
            }
        }
        expect(line: line, overlaps()).toEventually(beEmpty(), timeout: .seconds(2))
    }

    /// With a vertical bar, as on iPhone Duo, the system places the button there instead of the row.
    func expectCancelButtonInSearchFieldRow(line: UInt = #line) throws {
        let item = try XCTUnwrap(self.cancelItem())
        let buttonFrame = { () -> CGRect in
            guard let view = item.value(forKey: "view") as? UIView, view.window != nil else {
                return .null
            }
            return self.frame(of: view)
        }
        let searchField = try self.searchBar().searchTextField
        expect(line: line, buttonFrame().minX >= self.frame(of: searchField).maxX)
            .toEventually(beTrue(), timeout: .seconds(2))

        if Self.hasVerticalBar(self.window) {
            expect(line: line, Self.verticalBarFrame(of: self.window).contains(buttonFrame()))
                .toEventually(beTrue(), timeout: .seconds(2))
            return
        }

        expect(line: line, abs(buttonFrame().midY - self.frame(of: searchField).midY))
            .toEventually(beLessThan(1), timeout: .seconds(2))
    }

    /// Fails when another view covers the field, for example a placeholder.
    func expectSearchFieldReceivesTouches(line: UInt = #line) throws {
        let frame = try self.searchFieldFrame()
        let view = self.window.hitTest(CGPoint(x: frame.midX, y: frame.midY), with: nil)
        expect(line: line, view?.isDescendant(of: try self.searchBar())) == true
    }

    func navigationBarSeparatorAlpha() throws -> CGFloat {
        let navigationBar = try XCTUnwrap(self.screen.navigationController?.navigationBar)
        let separator = navigationBar.subviews.first {
            $0.frame.height == StyledNavigationController.Appearance.shadowViewHeight
        }
        return try XCTUnwrap(separator?.backgroundColor).cgColor.alpha
    }

    func subviews(of view: UIView) -> [UIView] {
        view.subviews.flatMap { [$0] + self.subviews(of: $0) }
    }

    func waitForLateCallbacks() {
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.5))
    }

    static func hasVerticalBar(_ window: UIWindow) -> Bool {
        if #available(iOS 27.1, *) {
            return window.traitCollection.verticalBarEdge != .unspecified
        }
        return false
    }

    /// The vertical bar takes the trailing safe area over the whole height.
    static func verticalBarFrame(of window: UIWindow) -> CGRect {
        let width = window.safeAreaInsets.right
        return CGRect(x: window.bounds.maxX - width, y: 0, width: width, height: window.bounds.height)
    }

    static func skipUnlessTabsAreAboveContent() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "iPad only")
        guard #available(iOS 18.0, *) else {
            throw XCTSkip("Tabs are at the bottom")
        }
    }
}
