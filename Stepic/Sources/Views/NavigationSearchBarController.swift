import SnapKit
import UIKit

/// Places a search bar and its cancel button on a screen and keeps the focus.
///
/// The bar takes the place of the title. Under the tabs of iPadOS 18 and later, which are shown in place of the title,
/// it gets its own row below them. The screen decides when the cancel button is visible, and receives the events of
/// the search bar as `delegate`. The cancel button clears the query and then calls `searchBarCancelButtonClicked`.
final class NavigationSearchBarController: NSObject {
    let searchBar: StepikSearchBar

    weak var delegate: UISearchBarDelegate?

    /// The button should stay while the search covers the content: without it there is no way back.
    var isCancelButtonVisible = false {
        didSet {
            if self.isCancelButtonVisible != oldValue {
                self.updateCancelButton()
            }
        }
    }

    /// The row draws the separator below itself, so the navigation bar must hide its own one.
    ///
    /// Valid once the screen is in the navigation stack.
    private(set) lazy var hasSeparateRow: Bool = {
        guard #available(iOS 18.0, *),
              DeviceInfo.current.isPad,
              let viewController = self.viewController,
              viewController.tabBarController != nil else {
            return false
        }

        let isTabBarHidden = viewController.navigationController?.viewControllers
            .contains(where: \.hidesBottomBarWhenPushed) ?? false
        return !isTabBarHidden
    }()

    /// Holds the search bar and the cancel button.
    var searchNavigationItem: UINavigationItem? {
        self.hasSeparateRow ? self.rowNavigationItem : self.viewController?.navigationItem
    }

    private(set) var isSearchBarShown = false
    /// The focus returns to the field after its text was cleared, the search itself has not started again.
    private(set) var isRestoringFocus = false

    private weak var viewController: UIViewController?

    private lazy var rowNavigationItem = UINavigationItem()
    private lazy var rowView: NavigationSearchBarRowView = {
        let navigationBar = UINavigationBar()
        navigationBar.items = [self.rowNavigationItem]
        return NavigationSearchBarRowView(navigationBar: navigationBar)
    }()
    private lazy var titleView: UIView = {
        if #available(iOS 26.0, *) {
            return NavigationSearchBarContainerView(searchBar: self.searchBar)
        }
        return self.searchBar
    }()
    private lazy var cancelBarButtonItem = UIBarButtonItem(
        barButtonSystemItem: .cancel,
        target: self,
        action: #selector(self.cancel)
    )

    private var shouldFocusOnAppear = false

    init(viewController: UIViewController, searchBar: StepikSearchBar) {
        self.viewController = viewController
        self.searchBar = searchBar
        super.init()
        searchBar.delegate = self
    }

    // MARK: Placement

    /// Shows the search bar. Does nothing to a bar that is already shown, except for returning a lost cancel button.
    func showSearchBar() {
        defer {
            self.updateCancelButton()
        }

        guard !self.isSearchBarShown, let viewController = self.viewController else {
            return
        }

        self.isSearchBarShown = true
        self.searchNavigationItem?.titleView = self.titleView

        if self.hasSeparateRow {
            // The row takes the space added to the safe area, so the content is laid out as below a taller bar.
            viewController.additionalSafeAreaInsets.top += NavigationSearchBarRowView.Appearance.height
            viewController.view.addSubview(self.rowView)
            self.rowView.snp.remakeConstraints { make in
                make.leading.trailing.equalToSuperview()
                make.bottom.equalTo(viewController.view.safeAreaLayoutGuide.snp.top)
                make.height.equalTo(NavigationSearchBarRowView.Appearance.height)
            }
            self.updateNavigationBarSeparator()
        }

        if self.shouldFocusOnAppear, viewController.viewIfLoaded?.window != nil {
            viewController.navigationController?.navigationBar.layoutIfNeeded()
            self.focus()
        }
    }

    /// Removes the search bar. The text and the focus return with the next `showSearchBar()`.
    func hideSearchBar() {
        guard self.isSearchBarShown, let viewController = self.viewController else {
            return
        }

        let wasFocused = self.searchBar.searchTextField.isFirstResponder
        self.isSearchBarShown = false
        self.searchNavigationItem?.titleView = nil

        if self.hasSeparateRow {
            viewController.additionalSafeAreaInsets.top -= NavigationSearchBarRowView.Appearance.height
            self.rowView.removeFromSuperview()
            self.updateNavigationBarSeparator()
        }

        self.updateCancelButton()
        self.shouldFocusOnAppear = wasFocused
    }

    // MARK: Focus

    /// Right after a tab switch the search bar may be not on screen yet, then it gets the focus in `viewDidAppear()`.
    func focus() {
        let isFocused = self.searchBar.becomeFirstResponder()
        self.shouldFocusOnAppear = !isFocused
    }

    /// The screen calls it from its own `viewDidAppear(_:)`.
    func viewDidAppear() {
        if self.shouldFocusOnAppear, self.isSearchBarShown {
            self.shouldFocusOnAppear = false
            self.searchBar.becomeFirstResponder()
        }
    }

    // MARK: Cancel

    @objc
    func cancel() {
        self.searchBar.resignFirstResponder()
        self.searchBar.text = ""
        self.searchBar.endEditing(true)
        self.shouldFocusOnAppear = false
        self.delegate?.searchBarCancelButtonClicked?(self.searchBar)
    }

    private func updateCancelButton() {
        let isVisible = self.isCancelButtonVisible && self.isSearchBarShown

        guard let navigationItem = self.searchNavigationItem else {
            return
        }

        // The buttons of the screen keep their places at the edge, the cancel button goes next to the search field.
        let items = navigationItem.rightBarButtonItems ?? []
        if isVisible != items.contains(self.cancelBarButtonItem) {
            let screenItems = items.filter { $0 !== self.cancelBarButtonItem }
            navigationItem.setRightBarButtonItems(
                isVisible ? screenItems + [self.cancelBarButtonItem] : screenItems,
                animated: true
            )
        }
    }

    private func updateNavigationBarSeparator() {
        // Before the screen appears, the navigation controller asks it for the appearance itself.
        guard let viewController = self.viewController, viewController.viewIfLoaded?.window != nil else {
            return
        }

        viewController.styledNavigationController?.changeShadowViewAlpha(
            self.isSearchBarShown ? 0 : 1,
            sender: viewController
        )
    }
}

// MARK: - NavigationSearchBarController: UISearchBarDelegate -

extension NavigationSearchBarController: UISearchBarDelegate {
    func searchBarTextDidBeginEditing(_ searchBar: UISearchBar) {
        self.shouldFocusOnAppear = false
        self.delegate?.searchBarTextDidBeginEditing?(searchBar)
    }

    func searchBarTextDidEndEditing(_ searchBar: UISearchBar) {
        self.delegate?.searchBarTextDidEndEditing?(searchBar)
    }

    func searchBarCancelButtonClicked(_ searchBar: UISearchBar) {
        // On iPad the system also reports a tap on the clear button here, because the bar has no cancel button itself.
        guard searchBar.text?.isEmpty ?? true else {
            return
        }

        self.cancel()
    }

    func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) {
        // Clearing a submitted query starts a new one.
        if searchText.isEmpty && !searchBar.searchTextField.isFirstResponder {
            guard self.isCancelButtonVisible else {
                return
            }

            self.isRestoringFocus = true
            searchBar.becomeFirstResponder()
            self.isRestoringFocus = false
        }

        self.delegate?.searchBar?(searchBar, textDidChange: searchText)
    }

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        searchBar.resignFirstResponder()
        self.delegate?.searchBarSearchButtonClicked?(searchBar)
    }

    func searchBarBookmarkButtonClicked(_ searchBar: UISearchBar) {
        self.delegate?.searchBarBookmarkButtonClicked?(searchBar)
    }
}
