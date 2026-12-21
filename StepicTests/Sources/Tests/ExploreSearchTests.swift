@testable import Stepic

import Nimble
import UIKit
import XCTest

/// Drives the catalog search inside the hierarchy of the app: window, tab bar, navigation, the screen.
@MainActor
final class ExploreSearchTests: XCTestCase {
    private var window: UIWindow?
    private var interactor = ExploreInteractorStub()
    private var analytics = AnalyticsSpy()
    private var explore: ExploreViewController?

    override func setUpWithError() throws {
        try super.setUpWithError()
        try self.showCatalog()
    }

    override func tearDown() {
        self.window?.endEditing(true)
        self.window?.isHidden = true
        self.window = nil
        self.explore = nil
        super.tearDown()
    }

    // MARK: Search

    func testTypingShowsSuggestionsForQuery() throws {
        try self.enter("Python")

        expect(try self.results().view.isHidden) == false
        expect(try self.results().state) == .suggestions
        expect(try self.results().presenter?.query) == "Python"
        expect(self.analytics.names) == ["Course search started"]
    }

    func testSubmittingShowsCourses() throws {
        try self.enter("Python")
        try self.submit()

        expect(try self.results().view.isHidden) == false
        expect(try self.results().state) == .courses
        expect(try self.searchBar().text) == "Python"
        expect(try self.searchBar().searchTextField.isFirstResponder) == false
    }

    func testSelectingSuggestionUpdatesQueryAndShowsCourses() throws {
        try self.enter("Py")
        try self.results().presenter?.didSelectSuggestion(suggestion: "python", position: 0)

        expect(try self.searchBar().text) == "python"
        expect(try self.results().state) == .courses
    }

    func testCancellingReturnsToCatalog() throws {
        try self.enter("Python")
        self.interactor.updatedFilters = []
        try self.cancel()

        try self.expectCatalog()
        expect(self.interactor.updatedFilters) == [[]]
        expect(self.analytics.names) == ["Course search started", "search_cancelled"]
    }

    func testCancellingSubmittedQueryReturnsToCatalog() throws {
        try self.enter("Python")
        try self.submit()
        try self.searchBar().becomeFirstResponder()
        try self.cancel()

        try self.expectCatalog()
        expect(self.analytics.names) == ["Course search started", "Course search started", "search_cancelled"]
    }

    func testSearchCanStartAgainAfterCancelling() throws {
        try self.enter("Python")
        try self.cancel()
        try self.expectCatalog()
        try self.enter("Swift")

        expect(try self.results().view.isHidden) == false
        expect(try self.results().presenter?.query) == "Swift"
    }

    /// The clear button may take the focus away. Without this, empty suggestions cover the catalog.
    func testClearingQueryWithoutFocusReturnsToCatalog() throws {
        try self.enter("Python")
        let searchBar = try self.searchBar()
        searchBar.resignFirstResponder()
        searchBar.text = ""
        searchBar.delegate?.searchBar?(searchBar, textDidChange: "")

        try self.expectCatalog()
        expect(self.analytics.names) == ["Course search started", "search_cancelled"]
    }

    func testDeletingQueryWhileTypingKeepsSearch() throws {
        try self.enter("P")
        try self.searchBar().searchTextField.deleteBackward()

        expect(try self.searchBar().searchTextField.isFirstResponder) == true
        expect(try self.results().view.isHidden) == false
        expect(try self.results().presenter?.query).to(beEmpty())
        expect(self.analytics.names) == ["Course search started"]
    }

    func testSearchOpensFromAnotherScreen() throws {
        try self.catalog().displaySearchCourses(viewModel: .init())

        expect(try self.searchBar().searchTextField.isFirstResponder) == true
        expect(try self.results().view.isHidden) == false
    }

    /// `TabBarRouter` opens the search in the same run loop pass that selects the tab.
    func testSearchOpensRightAfterSwitchingToCatalog() throws {
        let tabBarController = try XCTUnwrap(self.catalog().tabBarController)
        tabBarController.selectedIndex = 0
        expect(try self.catalog().view.window).toEventually(beNil(), timeout: .seconds(5))

        tabBarController.selectedIndex = 1
        try self.catalog().displaySearchCourses(viewModel: .init())

        expect(try self.results().view.isHidden) == false
        expect(try self.searchBar().searchTextField.isFirstResponder)
            .toEventually(beTrue(), timeout: .seconds(2))
        try self.cancel()
        try self.expectCatalog()
    }

    // MARK: Filters

    func testFilterButtonOpensFiltersOfVisibleContent() throws {
        let searchBar = try self.searchBar()
        expect(searchBar.showsBookmarkButton) == true

        searchBar.delegate?.searchBarBookmarkButtonClicked?(searchBar)
        expect(self.interactor.filterPresentations) == [.catalog]

        try self.enter("Python")
        try self.submit()
        searchBar.delegate?.searchBarBookmarkButtonClicked?(searchBar)
        expect(self.interactor.filterPresentations) == [.catalog, .searchResults]
    }

    func testFiltersOpenOverSearchResults() throws {
        try self.enter("Python")
        try self.submit()
        try self.catalog().displaySearchResultsCourseListFilter(viewModel: self.makeFilterViewModel())

        try self.expectFiltersOnScreen()
    }

    func testFiltersAppliedInCatalogShowResultsThatCanBeCancelled() throws {
        try self.catalog().displayExploreCourseListFilter(
            viewModel: .init(presentationDescription: self.makeFilterViewModel().presentationDescription)
        )
        let filters = try self.expectFiltersOnScreen()
        let interactor = Mirror(reflecting: filters).descendant("interactor") as? CourseListFilterInteractor
        let output = try XCTUnwrap(interactor?.moduleOutput)
        output.handleCourseListFilterDidFinishWithFilters([.isPaid(false)])

        expect(self.interactor.updatedFilters.last) == [.isPaid(false)]
        expect(try self.results().view.isHidden) == false
        expect(try self.results().state) == .courses

        filters.dismiss(animated: false)
        if UIDevice.current.userInterfaceIdiom == .pad {
            expect(try self.isCancelButtonVisible()) == true
        }
        try self.cancel()
        try self.expectCatalog()
    }

    // MARK: Navigation

    func testResultsSurviveOpeningCourseAndSwitchingTabs() throws {
        try self.enter("Python")
        try self.submit()

        let navigationController = try XCTUnwrap(self.catalog().navigationController)
        navigationController.pushViewController(UIViewController(), animated: false)
        navigationController.popViewController(animated: false)
        navigationController.tabBarController?.selectedIndex = 0
        navigationController.tabBarController?.selectedIndex = 1

        expect(try self.searchBar().window).toEventuallyNot(beNil())
        expect(try self.searchBar().text) == "Python"
        expect(try self.results().view.isHidden) == false
        try self.cancel()
        try self.expectCatalog()
    }

    // MARK: iPad

    func testCancelButtonStaysWhileResultsAreVisibleOnPad() throws {
        try self.skipUnlessPad()
        expect(try self.isCancelButtonVisible()) == false

        try self.enter("Python")
        expect(try self.isCancelButtonVisible()) == true

        try self.submit()
        expect(try self.isCancelButtonVisible()) == true

        try self.cancel()
        expect(try self.isCancelButtonVisible()) == false
    }

    func testTabBarDoesNotCoverSearchFieldOnPad() throws {
        try self.skipUnlessPad()
        guard #available(iOS 18.0, *) else {
            throw XCTSkip("Tabs are at the bottom")
        }

        try self.expectSearchFieldOutsideTabs()
        try self.enter("Python")
        try self.expectSearchFieldOutsideTabs()
        try self.submit()
        try self.expectSearchFieldOutsideTabs()
        try self.cancel()
        try self.expectSearchFieldOutsideTabs()
    }

    // MARK: Helpers

    private func showCatalog() throws {
        let explore = ExploreViewController(interactor: self.interactor, analytics: self.analytics)
        let tabBarController = UITabBarController()
        tabBarController.viewControllers = ["Home", "Catalog", "Profile", "Notifications"].map { title in
            let screen = title == "Catalog" ? explore : UIViewController()
            let navigationController = StyledNavigationController(rootViewController: screen)
            navigationController.tabBarItem = UITabBarItem(title: title, image: nil, tag: 0)
            return navigationController
        }
        tabBarController.selectedIndex = 1

        let windowScene = try XCTUnwrap(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        )
        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = tabBarController
        window.makeKeyAndVisible()
        self.window = window
        self.explore = explore

        expect(self.analytics.names).toEventually(equal(["Catalog screen opened"]), timeout: .seconds(5))
        expect(try self.searchBar().window).toEventuallyNot(beNil(), timeout: .seconds(5))
        self.analytics.reset()
    }

    private func catalog() throws -> ExploreViewController {
        try XCTUnwrap(self.explore)
    }

    private func results() throws -> SearchResultsViewController {
        try XCTUnwrap(try self.catalog().children.compactMap { $0 as? SearchResultsViewController }.first)
    }

    private func searchBar() throws -> UISearchBar {
        let navigationItem = try self.catalog().navigationItem
        return try XCTUnwrap(navigationItem.searchController?.searchBar ?? navigationItem.titleView as? UISearchBar)
    }

    private func isCancelButtonVisible() throws -> Bool {
        try self.catalog().navigationItem.rightBarButtonItem != nil
    }

    private func enter(_ text: String) throws {
        let searchBar = try self.searchBar()
        expect(searchBar.becomeFirstResponder()) == true
        searchBar.searchTextField.insertText(text)
        // An active search controller is presented with an animation.
        expect(self.explore?.presentedViewController?.transitionCoordinator).toEventually(beNil(), timeout: .seconds(5))
    }

    private func submit() throws {
        let searchBar = try self.searchBar()
        searchBar.delegate?.searchBarSearchButtonClicked?(searchBar)
    }

    private func cancel() throws {
        if let item = try self.catalog().navigationItem.rightBarButtonItem, let action = item.action {
            UIApplication.shared.sendAction(action, to: item.target, from: item, for: nil)
        } else {
            let searchBar = try self.searchBar()
            searchBar.delegate?.searchBarCancelButtonClicked?(searchBar)
        }
    }

    private func expectCatalog(line: UInt = #line) throws {
        // Let late callbacks of the search field arrive: they must not cover the catalog again.
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.5))
        expect(line: line, try self.results().view.isHidden) == true
        expect(line: line, try self.searchBar().text ?? "").to(beEmpty())
        expect(line: line, try self.searchBar().searchTextField.isFirstResponder) == false
    }

    private func makeFilterViewModel() -> Explore.SearchResultsCourseListFilterPresentation.ViewModel {
        .init(presentationDescription: .init(availableFilters: .all, prefilledFilters: [], defaultCourseLanguage: .any))
    }

    @discardableResult
    private func expectFiltersOnScreen(line: UInt = #line) throws -> CourseListFilterViewController {
        let filters = { () -> CourseListFilterViewController? in
            // An active search controller is presented too, so the filters may open from any of these screens.
            [self.window?.rootViewController, self.explore, self.explore?.presentedViewController]
                .compactMap { ($0?.presentedViewController as? UINavigationController)?.viewControllers.first }
                .compactMap { $0 as? CourseListFilterViewController }
                .first
        }
        expect(line: line, filters()?.viewIfLoaded?.window).toEventuallyNot(beNil(), timeout: .seconds(5))
        expect(line: line, filters()?.transitionCoordinator).toEventually(beNil(), timeout: .seconds(5))
        return try XCTUnwrap(filters())
    }

    private func skipUnlessPad() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "iPad only")
    }

    private func expectSearchFieldOutsideTabs(line: UInt = #line) throws {
        let window = try XCTUnwrap(self.window)
        // The tabs above the content have no public frame.
        let tabsFrames = {
            self.subviews(of: window)
                .filter { String(describing: type(of: $0)).contains("FloatingTabBarItemView") }
                .map { $0.convert($0.bounds, to: nil) }
        }
        expect(line: line, tabsFrames()).toEventuallyNot(beEmpty(), timeout: .seconds(5))

        let searchField = try self.searchBar().searchTextField
        let searchFieldFrame = { searchField.convert(searchField.bounds, to: nil) }
        expect(line: line, tabsFrames().filter { $0.intersects(searchFieldFrame()) })
            .toEventually(beEmpty(), timeout: .seconds(2))
        expect(line: line, window.bounds.contains(searchFieldFrame())) == true
        expect(line: line, searchFieldFrame().width) > 200
    }

    private func subviews(of view: UIView) -> [UIView] {
        view.subviews.flatMap { [$0] + self.subviews(of: $0) }
    }
}

private final class ExploreInteractorStub: ExploreInteractorProtocol {
    enum FilterPresentation {
        case catalog
        case searchResults
    }

    var updatedFilters: [[CourseListFilter.Filter]] = []
    private(set) var filterPresentations: [FilterPresentation] = []

    func doContentLoad(request: Explore.ContentLoad.Request) {}

    func doLanguageSwitchBlockLoad(request: Explore.LanguageSwitchAvailabilityCheck.Request) {}

    func doSearchResultsCourseListFiltersUpdate(request: Explore.SearchResultsCourseListFiltersUpdate.Request) {
        self.updatedFilters.append(request.filters)
    }

    func doSearchResultsCourseListFilterPresentation(
        request: Explore.SearchResultsCourseListFilterPresentation.Request
    ) {
        self.filterPresentations.append(.searchResults)
    }

    func doExploreCourseListFilterPresentation(request: Explore.ExploreCourseListFilterPresentation.Request) {
        self.filterPresentations.append(.catalog)
    }

    func doFullscreenCourseListPresentation(request: BaseExplore.FullscreenCourseListModulePresentation.Request) {}

    func doOnlineModeReset(request: BaseExplore.TryToSetOnline.Request) {}
}

private final class AnalyticsSpy: Analytics {
    private(set) var names: [String] = []

    func send(_ event: AnalyticsEvent, forceSend: Bool) {
        self.names.append(event.name)
    }

    func reset() {
        self.names = []
    }
}
