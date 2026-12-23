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

    func testClearButtonKeepsSearch() throws {
        try self.enter("Python")
        try self.tapClearButton()

        try self.expectEmptySearch()
        expect(self.analytics.names) == ["Course search started"]
        try self.cancel()
        try self.expectCatalog()
    }

    func testClearButtonKeepsSearchAfterSubmitting() throws {
        try self.enter("Python")
        try self.submit()
        try self.tapClearButton()

        try self.expectEmptySearch()
        expect(try self.results().state) == .suggestions
    }

    func testLosingFocusWithEmptyQueryReturnsToCatalog() throws {
        expect(try self.searchBar().becomeFirstResponder()) == true
        expect(try self.results().view.isHidden) == false
        try self.searchBar().resignFirstResponder()

        try self.expectCatalog()
        expect(self.analytics.names) == ["Course search started", "search_cancelled"]
    }

    func testLosingFocusWithQueryKeepsSuggestions() throws {
        try self.enter("Python")
        try self.searchBar().resignFirstResponder()
        self.waitForLateCallbacks()

        expect(try self.results().view.isHidden) == false
        expect(try self.results().state) == .suggestions
        expect(try self.searchBar().text) == "Python"
        expect(try self.isCancelButtonVisible()) == true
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

    func testOpeningFiltersKeepsEmptySearch() throws {
        let searchBar = try self.searchBar()
        expect(searchBar.becomeFirstResponder()) == true
        searchBar.resignFirstResponder()
        try self.catalog().displaySearchResultsCourseListFilter(viewModel: self.makeFilterViewModel())

        try self.expectFiltersOnScreen()
        expect(try self.results().view.isHidden) == false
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
        expect(try self.isCancelButtonVisible()) == true
        try self.cancel()
        try self.expectCatalog()
        expect(try self.isCancelButtonVisible()) == false
    }

    func testCancellingFilteredResultsReturnsToCatalog() throws {
        try self.enter("Python")
        try self.submit()
        self.interactor.doSearchResultsCourseListFiltersUpdate(request: .init(filters: [.isPaid(false)]))
        expect(try self.results().state) == .courses
        // The check of an empty search that follows the submit must not close the results instead of the button.
        self.waitForLateCallbacks()
        try self.cancel()

        try self.expectCatalog()
        expect(try self.isCancelButtonVisible()) == false
        expect(self.analytics.names) == ["Course search started", "search_cancelled"]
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

    // MARK: Layout

    func testCancelButtonStaysWhileResultsAreVisible() throws {
        expect(try self.isCancelButtonVisible()) == false

        try self.enter("Python")
        expect(try self.isCancelButtonVisible()) == true

        try self.submit()
        expect(try self.isCancelButtonVisible()) == true
        try self.expectCancelButtonInSearchFieldRow()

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
        self.interactor.presenter.viewController = explore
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
        try self.catalog().searchBarController.searchBar
    }

    private func isCancelButtonVisible() throws -> Bool {
        try self.catalog().searchBarController.searchNavigationItem?.rightBarButtonItem != nil
    }

    private func enter(_ text: String) throws {
        let searchBar = try self.searchBar()
        expect(searchBar.becomeFirstResponder()) == true
        searchBar.searchTextField.insertText(text)
    }

    private func submit() throws {
        let searchBar = try self.searchBar()
        searchBar.delegate?.searchBarSearchButtonClicked?(searchBar)
    }

    /// Taps the button itself: the system calls different delegate methods for it on iPad and iPhone.
    private func tapClearButton() throws {
        let clearButton = try self.searchBar().searchTextField.value(forKey: "clearButton") as? UIButton
        try XCTUnwrap(clearButton).sendActions(for: .touchUpInside)
    }

    private func cancel() throws {
        let item = try XCTUnwrap(self.catalog().searchBarController.searchNavigationItem?.rightBarButtonItem)
        let action = try XCTUnwrap(item.action)
        UIApplication.shared.sendAction(action, to: item.target, from: item, for: nil)
    }

    private func expectCatalog(line: UInt = #line) throws {
        // They must not cover the catalog again.
        self.waitForLateCallbacks()
        expect(line: line, try self.results().view.isHidden) == true
        expect(line: line, try self.searchBar().text ?? "").to(beEmpty())
        expect(line: line, try self.searchBar().searchTextField.isFirstResponder) == false
    }

    private func expectEmptySearch(line: UInt = #line) throws {
        self.waitForLateCallbacks()
        expect(line: line, try self.results().view.isHidden) == false
        expect(line: line, try self.searchBar().text ?? "").to(beEmpty())
        expect(line: line, try self.searchBar().searchTextField.isFirstResponder) == true
        expect(line: line, try self.isCancelButtonVisible()) == true
    }

    private func waitForLateCallbacks() {
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.5))
    }

    private func makeFilterViewModel() -> Explore.SearchResultsCourseListFilterPresentation.ViewModel {
        .init(presentationDescription: .init(availableFilters: .all, prefilledFilters: [], defaultCourseLanguage: .any))
    }

    @discardableResult
    private func expectFiltersOnScreen(line: UInt = #line) throws -> CourseListFilterViewController {
        let filters = { () -> CourseListFilterViewController? in
            let presented = self.window?.rootViewController?.presentedViewController as? UINavigationController
            return presented?.viewControllers.first as? CourseListFilterViewController
        }
        expect(line: line, filters()?.viewIfLoaded?.window).toEventuallyNot(beNil(), timeout: .seconds(5))
        expect(line: line, filters()?.transitionCoordinator).toEventually(beNil(), timeout: .seconds(5))
        return try XCTUnwrap(filters())
    }

    /// With a vertical bar, as on iPhone Duo, the system places the button there instead of the row.
    private func expectCancelButtonInSearchFieldRow(line: UInt = #line) throws {
        let searchField = try self.searchBar().searchTextField
        let item = try XCTUnwrap(self.catalog().searchBarController.searchNavigationItem?.rightBarButtonItem)
        let searchFieldFrame = { searchField.convert(searchField.bounds, to: nil) }
        // `UIBarButtonItem` has no public access to its view.
        let buttonFrame = { () -> CGRect in
            guard let view = item.value(forKey: "view") as? UIView, view.window != nil else {
                return .null
            }
            return view.convert(view.bounds, to: nil)
        }
        expect(line: line, buttonFrame().minX >= searchFieldFrame().maxX)
            .toEventually(beTrue(), timeout: .seconds(2))

        let window = try XCTUnwrap(self.window)
        if SearchScreenHost.hasVerticalBar(window) {
            expect(line: line, SearchScreenHost.verticalBarFrame(of: window).contains(buttonFrame()))
                .toEventually(beTrue(), timeout: .seconds(2))
            return
        }

        expect(line: line, abs(buttonFrame().midY - searchFieldFrame().midY))
            .toEventually(beLessThan(1), timeout: .seconds(2))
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

    /// The real presenter passes the filters back to the screen, and they may start a new search there.
    let presenter = ExplorePresenter(urlFactory: StepikURLFactory())
    var updatedFilters: [[CourseListFilter.Filter]] = []
    private(set) var filterPresentations: [FilterPresentation] = []

    func doContentLoad(request: Explore.ContentLoad.Request) {}

    func doLanguageSwitchBlockLoad(request: Explore.LanguageSwitchAvailabilityCheck.Request) {}

    func doSearchResultsCourseListFiltersUpdate(request: Explore.SearchResultsCourseListFiltersUpdate.Request) {
        self.updatedFilters.append(request.filters)
        self.presenter.presentSearchResultsCourseListFiltersUpdateResult(
            response: .init(filters: request.filters.isEmpty ? [.courseLanguage(.any)] : request.filters)
        )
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
