@testable import Stepic

import Nimble
import UIKit
import XCTest

/// Drives the search of submissions inside the hierarchy of the app: window, tab bar, navigation, the screen.
@MainActor
final class SubmissionsSearchTests: XCTestCase {
    private var interactor = SubmissionsInteractorStub()
    private var host: SearchScreenHost?

    override func tearDown() {
        self.host?.close()
        self.host = nil
        super.tearDown()
    }

    // MARK: Search

    func testTypingSearchesSubmissions() throws {
        let host = try self.show()
        expect(try host.isFocused()) == false
        try host.enter("Ivan")

        expect(self.interactor.searches) == [.init(text: "Ivan", isForced: false)]
    }

    func testSubmittingForcesSearchAndRemovesFocus() throws {
        let host = try self.show()
        try host.enter("Ivan")
        try host.submit()

        expect(self.interactor.searches.last) == .init(text: "Ivan", isForced: true)
        expect(try host.isFocused()) == false
        expect(try host.searchBar().text) == "Ivan"
    }

    func testCancellingSearchesWithEmptyText() throws {
        let host = try self.show()
        try host.enter("Ivan")
        try host.cancel()

        host.waitForLateCallbacks()
        expect(self.interactor.searches) == [.init(text: "Ivan", isForced: false), .init(text: "", isForced: false)]
        expect(try host.searchBar().text ?? "").to(beEmpty())
        expect(try host.isFocused()) == false
        expect(host.isCancelButtonVisible()) == false
    }

    func testClearButtonKeepsSearchAfterSubmitting() throws {
        let host = try self.show()
        try host.enter("Ivan")
        try host.submit()
        expect(host.isCancelButtonVisible()) == true
        try host.tapClearButton()

        host.waitForLateCallbacks()
        expect(self.interactor.searches.last) == .init(text: "", isForced: false)
        expect(try host.searchBar().text ?? "").to(beEmpty())
        expect(try host.isFocused()) == true
        expect(host.isCancelButtonVisible()) == true
    }

    func testSearchByAuthorCanBeCancelled() throws {
        let host = try self.show()
        try self.screen().displaySearchTextUpdate(viewModel: .init(searchText: "id:1"))

        expect(try host.searchBar().text) == "id:1"
        try host.cancel()
        expect(self.interactor.searches) == [.init(text: "", isForced: false)]
        expect(host.isCancelButtonVisible()) == false
    }

    // MARK: Navigation item

    func testFilterButtonOpensFilterDuringSearch() throws {
        let host = try self.show()
        try host.enter("Ivan")
        try self.screen().displayFilterButtonActiveState(viewModel: .init(isActive: true))

        let filterItem = try XCTUnwrap(self.filterItem())
        let button = try XCTUnwrap(filterItem.customView as? CourseListFilterBarButtonItemContentView)
        expect(button.window).toEventuallyNot(beNil(), timeout: .seconds(2))
        expect(button.isCircleHidden) == false
        button.sendActions(for: .touchUpInside)
        expect(self.interactor.filterPresentationsCount) == 1
    }

    func testLoadedSubmissionsKeepTextAndButtons() throws {
        let host = try self.show()
        try host.enter("Ivan")
        try self.screen().displaySubmissions(viewModel: self.makeSubmissions(isFilterAvailable: true))
        host.waitForLateCallbacks()

        expect(host.searchBars().count) == 1
        expect(try host.searchBar().text) == "Ivan"
        expect(try host.isFocused()) == true
        expect(host.isCancelButtonVisible()) == true
        expect(self.filterItem() != nil) == true
    }

    func testStudentHasNoSearch() throws {
        let host = try self.show(isFilterAvailable: false)
        try self.screen().displaySubmissions(viewModel: self.makeSubmissions(isFilterAvailable: false))

        expect(host.searchBars()).to(beEmpty())
        expect(self.filterItem() == nil) == true
    }

    func testSearchReturnsWithTextAndFocus() throws {
        let host = try self.show()
        let initialInset = try self.screen().additionalSafeAreaInsets.top
        try host.enter("Ivan")
        for isFilterAvailable in [false, true, false, true] {
            try self.screen().displaySubmissions(viewModel: self.makeSubmissions(isFilterAvailable: isFilterAvailable))
            host.waitForLateCallbacks()
            expect(host.searchBars().count) == (isFilterAvailable ? 1 : 0)
            expect(self.filterItem() != nil) == isFilterAvailable
            expect(host.isCancelButtonVisible()) == isFilterAvailable
        }

        expect(try host.searchBar().text) == "Ivan"
        expect(try host.isFocused()) == true
        expect(try self.screen().additionalSafeAreaInsets.top) == initialInset
    }

    func testModalScreenKeepsSearchInTitle() throws {
        let host = try self.show(.modal)
        let screen = try self.screen()

        let titleView = try XCTUnwrap(screen.navigationItem.titleView)
        expect(try host.searchBar().isDescendant(of: titleView)) == true
        expect(screen.navigationItem.leftBarButtonItem != nil) == true
        expect(screen.additionalSafeAreaInsets.top) == 0
    }

    // MARK: Layout

    func testTabBarDoesNotCoverSearchFieldOnPad() throws {
        try SearchScreenHost.skipUnlessTabsAreAboveContent()
        let host = try self.show()

        try host.expectSearchFieldOutsideTabs()
        try host.enter("Ivan")
        try host.expectSearchFieldOutsideTabs()
        try host.submit()
        try host.expectSearchFieldOutsideTabs()
    }

    func testBarItemsDoNotOverlap() throws {
        for presentation in [SearchScreenHost.Presentation.tab, .modal] {
            self.host?.close()
            let host = try self.show(presentation)
            try host.enter("Ivan")

            try host.expectBarItemsDoNotOverlap()
            try host.expectCancelButtonInSearchFieldRow()
        }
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

    private func show(
        _ presentation: SearchScreenHost.Presentation = .tab,
        isFilterAvailable: Bool = true
    ) throws -> SearchScreenHost {
        let screen = SubmissionsViewController(
            interactor: self.interactor,
            isSelectionEnabled: false,
            initialIsSubmissionsFilterAvailable: isFilterAvailable
        )
        let host = try SearchScreenHost(screen: screen, presentation: presentation)
        self.host = host
        return host
    }

    private func screen() throws -> SubmissionsViewController {
        try XCTUnwrap(self.host?.screen as? SubmissionsViewController)
    }

    private func filterItem() -> UIBarButtonItem? {
        self.host?.screen.navigationItem.rightBarButtonItems?.first { $0 is CourseListFilterBarButtonItem }
    }

    private func makeSubmissions(isFilterAvailable: Bool) -> Submissions.SubmissionsLoad.ViewModel {
        .init(
            state: .result(
                data: .init(submissions: [], isSubmissionsFilterAvailable: isFilterAvailable, hasNextPage: false)
            )
        )
    }
}

private final class SubmissionsInteractorStub: SubmissionsInteractorProtocol {
    struct Search: Equatable {
        let text: String
        let isForced: Bool
    }

    private(set) var searches: [Search] = []
    private(set) var filterPresentationsCount = 0

    func doSubmissionsLoad(request: Submissions.SubmissionsLoad.Request) {}

    func doNextSubmissionsLoad(request: Submissions.NextSubmissionsLoad.Request) {}

    func doSubmissionPresentation(request: Submissions.SubmissionPresentation.Request) {}

    func doSubmissionSelection(request: Submissions.SubmissionSelection.Request) {}

    func doReviewPresentation(request: Submissions.ReviewPresentation.Request) {}

    func doFilterPresentation(request: Submissions.FilterPresentation.Request) {
        self.filterPresentationsCount += 1
    }

    func doSearchSubmissions(request: Submissions.SearchSubmissions.Request) {
        self.searches.append(.init(text: request.text, isForced: request.forceSearch))
    }
}
