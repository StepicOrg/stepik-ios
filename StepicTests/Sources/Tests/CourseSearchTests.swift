@testable import Stepic

import IQKeyboardManagerSwift
import Nimble
import PromiseKit
import UIKit
import XCTest

/// Drives the search in a course inside the hierarchy of the app: window, tab bar, navigation, the screen.
@MainActor
final class CourseSearchTests: XCTestCase {
    private var interactor = CourseSearchInteractorStub()
    private var host: SearchScreenHost?

    override func tearDown() {
        self.host?.close()
        self.host = nil
        super.tearDown()
    }

    // MARK: Search

    func testSearchFieldIsFocusedOnFirstOpening() throws {
        let host = try self.show()

        expect(try host.isFocused()).toEventually(beTrue(), timeout: .seconds(2))
        expect(IQKeyboardManager.shared.shouldResignOnTouchOutside) == false
        expect(self.interactor.suggestionsLoadsCount) == 1
    }

    func testTypingUpdatesQuery() throws {
        let host = try self.show()
        try host.enter("Python")

        expect(self.interactor.queries) == ["Python"]
    }

    func testSubmittingLoadsResultsAndRemovesFocus() throws {
        let host = try self.show()
        try host.enter("Python")
        try host.submit()

        expect(self.interactor.resultsLoadsCount) == 1
        expect(try host.isFocused()) == false
        expect(try host.searchBar().text) == "Python"
    }

    func testCancellingClearsSearch() throws {
        let host = try self.show()
        try host.enter("Python")
        try host.submit()
        try self.screen().displaySearchResults(viewModel: self.makeResults())
        expect(try self.screen().isPlaceholderShown) == false

        try host.searchBar().becomeFirstResponder()
        try host.cancel()

        try self.expectClosedSearch()
        expect(self.interactor.queries) == ["Python", ""]
    }

    func testCancelButtonStaysWhileResultsAreVisible() throws {
        let host = try self.show()
        expect(host.isCancelButtonVisible()).toEventually(beTrue(), timeout: .seconds(2))
        try host.enter("Python")
        try host.submit()

        try host.expectCancelButtonInSearchFieldRow()
        try host.cancel()
        try self.expectClosedSearch()
    }

    func testClearButtonKeepsSearch() throws {
        let host = try self.show()
        try host.enter("Python")
        try host.tapClearButton()

        try self.expectEmptySearch()
        try host.cancel()
        try self.expectClosedSearch()
    }

    func testClearButtonKeepsSearchAfterSubmitting() throws {
        let host = try self.show()
        try host.enter("Python")
        try host.submit()
        try host.tapClearButton()

        try self.expectEmptySearch()
        expect(self.interactor.queries) == ["Python", ""]
    }

    func testLosingFocusWithEmptyQueryHidesCancelButton() throws {
        let host = try self.show()
        try host.searchBar().resignFirstResponder()

        try self.expectClosedSearch()
        expect(self.interactor.queries).to(beEmpty())
    }

    func testSelectingSuggestionShowsItsResults() throws {
        let host = try self.show()
        try host.enter("Py")
        let screen = try self.screen()
        screen.courseSearchSuggestionTableViewAdapter(
            CourseSearchSuggestionsTableViewAdapter(delegate: screen),
            didSelectSuggestion: .init(uniqueIdentifier: "1", title: "python"),
            at: IndexPath(row: 0, section: 0)
        )

        expect(try host.searchBar().text) == "python"
        expect(try host.isFocused()) == false
        expect(self.interactor.queries) == ["Py", "python"]
        expect(self.interactor.resultsLoadsCount) == 1
        expect(host.isCancelButtonVisible()) == true
    }

    func testPlaceholderShowsCourseTitle() throws {
        let host = try self.show()
        try self.screen().displayCourseSearchLoadResult(
            viewModel: .init(placeholderText: "Search in the course Python", suggestions: [])
        )

        expect(try host.searchBar().placeholder) == "Search in the course Python"
        expect(try host.searchBar().autocapitalizationType) == UITextAutocapitalizationType.none
    }

    func testReturningFromResultKeepsQueryWithoutFocus() throws {
        let host = try self.show()
        try host.enter("Python")
        try host.submit()
        let navigationController = try XCTUnwrap(self.screen().navigationController)
        navigationController.pushViewController(UIViewController(), animated: false)
        host.waitForLateCallbacks()
        expect(IQKeyboardManager.shared.shouldResignOnTouchOutside) == true
        navigationController.popViewController(animated: false)
        host.waitForLateCallbacks()

        expect(try host.searchBar().text) == "Python"
        expect(try host.isFocused()) == false
    }

    // MARK: Late responses

    func testLateErrorDoesNotReplaceCancelledSearch() throws {
        let search = try self.showWithRequests()
        try search.host.enter("Python")
        try search.host.submit()
        try search.host.cancel()
        try self.expectClosedSearch()
        let texts = try self.placeholderTexts()

        search.provider.reject(at: 0)
        try self.expectClosedSearch()
        expect(try self.placeholderTexts()) == texts
    }

    func testLateResultsDoNotReplaceCancelledSearch() throws {
        let search = try self.showWithRequests()
        try search.host.enter("Python")
        try search.host.submit()
        try search.host.cancel()

        search.provider.fulfill(at: 0)
        try self.expectClosedSearch()
    }

    func testLateResultsDoNotReplaceNewSearch() throws {
        let search = try self.showWithRequests()
        try search.host.enter("Python")
        try search.host.submit()
        try search.host.cancel()
        try search.host.enter("Swift")
        try search.host.submit()
        expect(search.provider.queries) == ["Python", "Swift"]

        search.provider.fulfill(at: 1)
        search.host.waitForLateCallbacks()
        expect(try self.screen().isPlaceholderShown) == false
        search.provider.reject(at: 0)
        search.host.waitForLateCallbacks()
        expect(try self.screen().isPlaceholderShown) == false
    }

    func testErrorOfActiveSearchCanBeRetried() throws {
        let search = try self.showWithRequests()
        try search.host.enter("Python")
        try search.host.submit()
        search.provider.reject(at: 0)
        search.host.waitForLateCallbacks()
        expect(try self.screen().isPlaceholderShown) == true

        search.interactor.doSearchResultsLoad(request: .init(source: .searchQuery))
        search.provider.fulfill(at: 1)
        search.host.waitForLateCallbacks()
        expect(try self.screen().isPlaceholderShown) == false
    }

    // MARK: Layout

    func testTabBarDoesNotCoverSearchFieldOnPad() throws {
        try SearchScreenHost.skipUnlessTabsAreAboveContent()
        let host = try self.show()

        try host.expectSearchFieldOutsideTabs()
        try host.enter("Python")
        try host.expectSearchFieldOutsideTabs()
        try host.submit()
        try host.expectSearchFieldOutsideTabs()
    }

    func testPlaceholderDoesNotCoverSearchField() throws {
        let host = try self.show()
        try host.searchBar().resignFirstResponder()
        host.waitForLateCallbacks()

        expect(try self.screen().isPlaceholderShown) == true
        try host.expectSearchFieldReceivesTouches()
    }

    func testBarItemsDoNotOverlap() throws {
        let host = try self.show()
        try host.enter("Python")

        try host.expectBarItemsDoNotOverlap()
    }

    func testContentStartsBelowSearchField() throws {
        let host = try self.show()
        let searchFieldFrame = try host.searchFieldFrame()

        let tableViews = host.subviews(of: host.screen.view).compactMap { $0 as? UITableView }
        expect(tableViews.count) == 2
        expect(tableViews.filter { $0.adjustedContentInset.top < searchFieldFrame.maxY }).to(beEmpty())
    }

    /// The row of the search draws its own separator, the second one would cross the header in the middle.
    func testNavigationBarHidesSeparatorAboveSearchRow() throws {
        try SearchScreenHost.skipUnlessTabsAreAboveContent()
        let host = try self.show()

        expect(try host.navigationBarSeparatorAlpha()) == 0
    }

    func testSearchStaysInTitleWhenTabsAreHidden() throws {
        let host = try self.show(.tabWithHiddenTabs)

        expect(try host.searchBar().isDescendant(of: XCTUnwrap(host.screen.navigationItem.titleView))) == true
        expect(host.screen.additionalSafeAreaInsets.top) == 0
    }

    // MARK: Helpers

    private func show(_ presentation: SearchScreenHost.Presentation = .tab) throws -> SearchScreenHost {
        let host = try SearchScreenHost(
            screen: CourseSearchViewController(interactor: self.interactor),
            presentation: presentation
        )
        self.host = host
        return host
    }

    /// Uses the real interactor and presenter, the test decides when the requests finish.
    private func showWithRequests() throws -> (
        host: SearchScreenHost,
        provider: CourseSearchProviderStub,
        interactor: CourseSearchInteractor
    ) {
        let provider = CourseSearchProviderStub()
        let presenter = CourseSearchPresenter()
        let interactor = CourseSearchInteractor(
            presenter: presenter,
            provider: provider,
            courseID: 1,
            analytics: AnalyticsStub()
        )
        let screen = CourseSearchViewController(interactor: interactor)
        presenter.viewController = screen
        let host = try SearchScreenHost(screen: screen, presentation: .tab)
        self.host = host
        return (host, provider, interactor)
    }

    private func placeholderTexts() throws -> [String] {
        let host = try XCTUnwrap(self.host)
        return host.subviews(of: try self.screen().placeholderContainer.placeholderView).compactMap { view in
            (view as? UILabel)?.text
        }
    }

    private func screen() throws -> CourseSearchViewController {
        try XCTUnwrap(self.host?.screen as? CourseSearchViewController)
    }

    private func makeResults() -> CourseSearch.SearchResultsLoad.ViewModel {
        let result = CourseSearchResultViewModel(
            uniqueIdentifier: "1",
            title: "Lesson",
            coverImageURL: nil,
            likesCount: nil,
            learnersLabelText: nil,
            progressLabelText: nil,
            timeToCompleteLabelText: nil,
            comment: nil
        )
        return .init(state: .result(data: .init(searchResults: [result], hasNextPage: false)))
    }

    private func expectEmptySearch(line: UInt = #line) throws {
        let host = try XCTUnwrap(self.host)
        host.waitForLateCallbacks()
        expect(line: line, try host.searchBar().text ?? "").to(beEmpty())
        expect(line: line, try host.isFocused()) == true
        expect(line: line, host.isCancelButtonVisible()) == true
    }

    private func expectClosedSearch(line: UInt = #line) throws {
        let host = try XCTUnwrap(self.host)
        host.waitForLateCallbacks()
        expect(line: line, try host.searchBar().text ?? "").to(beEmpty())
        expect(line: line, try host.isFocused()) == false
        expect(line: line, host.isCancelButtonVisible()) == false
        expect(line: line, try self.screen().isPlaceholderShown) == true
    }
}

private final class CourseSearchInteractorStub: CourseSearchInteractorProtocol {
    private(set) var suggestionsLoadsCount = 0
    private(set) var queries: [String] = []
    private(set) var resultsLoadsCount = 0

    func doCourseSearchLoad(request: CourseSearch.CourseSearchLoad.Request) {}

    func doCourseSearchSuggestionsLoad(request: CourseSearch.CourseSearchSuggestionsLoad.Request) {
        self.suggestionsLoadsCount += 1
    }

    func doSearchQueryUpdate(request: CourseSearch.SearchQueryUpdate.Request) {
        self.queries.append(request.query)
    }

    func doSearchResultsLoad(request: CourseSearch.SearchResultsLoad.Request) {
        self.resultsLoadsCount += 1
    }

    func doNextSearchResultsLoad(request: CourseSearch.NextSearchResultsLoad.Request) {}

    func doCommentUserPresentation(request: CourseSearch.CommentUserPresentation.Request) {}

    func doCommentDiscussionPresentation(request: CourseSearch.CommentDiscussionPresentation.Request) {}

    func doSearchResultPresentation(request: CourseSearch.SearchResultPresentation.Request) {}
}

private final class CourseSearchProviderStub: CourseSearchProviderProtocol {
    private(set) var queries: [String] = []
    private var requests: [Resolver<([SearchResultPlainObject], Meta)>] = []

    func fetchCourse() -> Promise<Course?> { .value(nil) }

    func fetchSuggestions(fetchLimit: Int) -> Guarantee<[SearchQueryResult]> { .value([]) }

    func searchInCourse(query: String, page: Int) -> Promise<([SearchResultPlainObject], Meta)> {
        let (promise, resolver) = Promise<([SearchResultPlainObject], Meta)>.pending()
        self.queries.append(query)
        self.requests.append(resolver)
        return promise
    }

    func fulfill(at index: Int) {
        let result = SearchResultPlainObject(
            id: 1,
            position: 1,
            score: 1,
            targetID: 1,
            targetTypeString: "lesson",
            courseID: 1,
            courseOwnerID: nil,
            courseAuthorsIDs: nil,
            courseTitle: nil,
            courseCoverURL: nil,
            lessonID: 1,
            lessonOwnerID: nil,
            lessonTitle: "Lesson",
            lessonCoverURL: nil,
            stepID: nil,
            stepPosition: nil,
            commentID: nil,
            commentParentID: nil,
            commentUserID: nil,
            commentText: nil
        )
        self.requests[index].fulfill(([result], .oneAndOnlyPage))
    }

    func reject(at index: Int) {
        self.requests[index].reject(URLError(.timedOut))
    }
}

private final class AnalyticsStub: Analytics {
    func send(_ event: AnalyticsEvent, forceSend: Bool) {}
}
