@testable import Stepic

import Nimble
import PromiseKit
import SwiftyJSON
import UIKit
import XCTest

/// Apple refunds are processed by the server only, so an open course screen has to ask it for the current access.
@MainActor
final class CourseInfoAccessRefreshTests: XCTestCase {
    private let remoteConfigValues = RemoteConfigValuesStub()
    private let reachability = NetworkReachabilityServiceStub()
    private let tab = CourseInfoSubmoduleSpy()
    private let dataBackUpdateService = DataBackUpdateServiceSpy()
    private var courses: [Course] = []
    private var host: SearchScreenHost?

    override func tearDown() {
        self.host?.close()
        self.host = nil
        self.courses.forEach(CoreDataHelper.shared.context.delete)
        self.courses = []
        super.tearDown()
    }

    func testRefundIsShownAfterReturningToScreen() throws {
        let provider = try self.showPurchasedCourse()
        let tabUpdatesCount = self.tab.updatesCount
        self.refund(provider)

        try self.leaveAndReturn()

        expect(try self.buttonTitle()).toEventually(equal(self.notPurchasedTitle), timeout: .seconds(5))
        expect(self.tab.updatesCount) == tabUpdatesCount + 1
        expect(self.tab.isEnrolled) == false
    }

    func testRefundIsShownAfterReturningToApp() throws {
        let provider = try self.showPurchasedCourse()
        self.refund(provider)

        NotificationCenter.default.post(name: UIApplication.willEnterForegroundNotification, object: nil)

        expect(try self.buttonTitle()).toEventually(equal(self.notPurchasedTitle), timeout: .seconds(5))
    }

    func testRefundIsShownAfterNetworkRecovery() throws {
        let provider = try self.showPurchasedCourse()
        self.refund(provider)

        self.reachability.update(status: .unreachable)
        self.reachability.update(status: .reachable)

        expect(try self.buttonTitle()).toEventually(equal(self.notPurchasedTitle), timeout: .seconds(5))
    }

    /// A course list shares the stored course with the screen and can receive the refund first.
    func testTabsReceiveRefundLoadedByAnotherScreen() throws {
        let provider = try self.showPurchasedCourse()
        provider.course.enrolled = false

        try self.leaveAndReturn()

        expect(self.tab.isEnrolled).toEventually(beFalse(), timeout: .seconds(5))
    }

    func testRefundIsShownWhenPriceIsUnavailable() throws {
        let provider = try self.showPurchasedCourse()
        self.refund(provider)
        provider.mobileTier = nil

        try self.leaveAndReturn()

        expect(try self.buttonTitle()).toEventually(equal(self.notPurchasedTitle), timeout: .seconds(5))
    }

    func testPurchasedCourseKeepsAccessAndTabs() throws {
        let provider = try self.showPurchasedCourse()
        let fetchesCount = provider.remoteFetchesCount
        let tabUpdatesCount = self.tab.updatesCount

        try self.leaveAndReturn()

        expect(provider.remoteFetchesCount).toEventually(equal(fetchesCount + 1), timeout: .seconds(5))
        self.waitForMainQueue()
        expect(try self.buttonTitle()) == NSLocalizedString("WidgetButtonLearn", comment: "")
        expect(self.tab.updatesCount) == tabUpdatesCount
    }

    func testFailedRefreshKeepsCourseOnScreen() throws {
        let provider = try self.showPurchasedCourse()
        let fetchesCount = provider.remoteFetchesCount
        for answer in [Promise<Course?>(error: CourseInfoProvider.Error.networkFetchFailed), .value(nil)] {
            provider.remoteAnswer = { answer }
            try self.leaveAndReturn()
            self.waitForMainQueue()

            expect(try self.buttonTitle()) == NSLocalizedString("WidgetButtonLearn", comment: "")
        }
        expect(provider.remoteFetchesCount) == fetchesCount + 2

        self.refund(provider)
        try self.leaveAndReturn()

        expect(try self.buttonTitle()).toEventually(equal(self.notPurchasedTitle), timeout: .seconds(5))
    }

    func testRefundIsReportedToListsOnce() throws {
        let provider = try self.showPurchasedCourse()
        self.refund(provider)

        for _ in 0..<2 {
            try self.leaveAndReturn()
            self.waitForMainQueue()
        }

        expect(self.dataBackUpdateService.lostCoursesIDs) == [provider.course.id]
    }

    func testRefundFoundOnOpeningIsReportedToLists() throws {
        let provider = self.makePurchasedCourse()
        self.refund(provider)

        try self.showScreen(provider)

        expect(try self.buttonTitle()) == self.notPurchasedTitle
        expect(self.dataBackUpdateService.lostCoursesIDs) == [provider.course.id]
    }

    func testPurchasedCourseIsNotReportedToLists() throws {
        _ = try self.showPurchasedCourse()

        try self.leaveAndReturn()
        self.waitForMainQueue()

        expect(self.dataBackUpdateService.lostCoursesIDs).to(beEmpty())
    }

    func testFirstOpeningRequestsCourseOnce() throws {
        let provider = try self.showPurchasedCourse()
        self.reachability.update(status: .reachable)
        self.waitForMainQueue()

        expect(provider.remoteFetchesCount) == 1
    }

    func testCoursesWithoutPurchaseAreRequestedOnce() throws {
        for (isPaid, kind) in [(false, "plain"), (true, "showcase")] {
            let provider = self.makeCourse(isPaid: isPaid, kind: kind)
            try self.showScreen(provider)

            try self.leaveAndReturn()
            NotificationCenter.default.post(name: UIApplication.willEnterForegroundNotification, object: nil)
            self.reachability.update(status: .unreachable)
            self.reachability.update(status: .reachable)
            self.waitForMainQueue()

            expect(provider.remoteFetchesCount) == 1
            self.host?.close()
        }
    }

    func testFreeCourseOpenedOfflineIsRequestedAfterNetworkRecovery() throws {
        self.reachability.update(status: .unreachable)
        let provider = self.makeCourse(isPaid: false, kind: "plain")
        try self.showScreen(provider, remoteFetchesCount: 0)

        self.reachability.update(status: .reachable)
        self.waitForMainQueue()

        expect(provider.remoteFetchesCount) == 1
    }

    // MARK: Helpers

    /// The product of the course has no App Store price in tests, so the screen offers the wishlist.
    private var notPurchasedTitle: String {
        NSLocalizedString("CourseInfoPurchaseModalWishlistButtonAddToWishlistTitle", comment: "")
    }

    private func showPurchasedCourse() throws -> CourseInfoProviderStub {
        let provider = self.makePurchasedCourse()
        try self.showScreen(provider)
        expect(try self.buttonTitle()) == NSLocalizedString("WidgetButtonLearn", comment: "")
        return provider
    }

    private func makePurchasedCourse() -> CourseInfoProviderStub {
        self.makeCourse(isPaid: true, kind: "plain")
    }

    private func makeCourse(isPaid: Bool, kind: String) -> CourseInfoProviderStub {
        self.remoteConfigValues.values[.purchaseFlow] = CoursePurchaseFlowType.iap.rawValue

        var json = TestData.courseWithoutDefaultPromoCode
        json["is_paid"].bool = isPaid
        json["product_kind"].string = kind
        json["enrollment"].int = json["id"].intValue
        json["is_in_wishlist"].bool = false
        // The info tab would load the instructors from the network and change the course after the test
        json["instructors"] = []
        let course = Course(json: json)
        self.courses.append(course)

        let provider = CourseInfoProviderStub(course: course)
        provider.mobileTier = MobileTierPlainObject(id: "1", courseID: course.id, priceTier: nil, promoTier: nil)
        return provider
    }

    private func showScreen(_ provider: CourseInfoProviderStub, remoteFetchesCount: Int = 1) throws {
        let presenter = CourseInfoPresenter(urlFactory: StepikURLFactory())
        let interactor = CourseInfoInteractor.makeStubbed(
            provider: provider,
            presenter: presenter,
            remoteConfigValues: self.remoteConfigValues,
            networkReachabilityService: self.reachability,
            dataBackUpdateService: self.dataBackUpdateService,
            isAuthorized: true
        )
        let screen = CourseInfoViewController(interactor: interactor, availableTabs: [.info], initialTab: .info)
        presenter.viewController = screen
        interactor.doSubmodulesRegistration(request: .init(submodules: [1: self.tab]))
        self.host = try SearchScreenHost(screen: screen, presentation: .tab)

        expect(provider.remoteFetchesCount).toEventually(equal(remoteFetchesCount), timeout: .seconds(5))
        self.waitForMainQueue()
    }

    private func refund(_ provider: CourseInfoProviderStub) {
        provider.remoteAnswer = { [course = provider.course] in
            course.enrolled = false
            return .value(course)
        }
    }

    private func leaveAndReturn() throws {
        let screen = try XCTUnwrap(self.host?.screen)
        let navigationController = try XCTUnwrap(screen.navigationController)
        navigationController.pushViewController(UIViewController(), animated: false)
        expect(screen.view.window).toEventually(beNil(), timeout: .seconds(5))
        navigationController.popViewController(animated: false)
        expect(screen.view.window).toEventuallyNot(beNil(), timeout: .seconds(5))
    }

    /// Lets the finished requests reach the screen.
    private func waitForMainQueue() {
        let expectation = self.expectation(description: "The main queue is free")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { expectation.fulfill() }
        self.wait(for: [expectation], timeout: 5)
    }

    private func buttonTitle() throws -> String? {
        let screen = try XCTUnwrap(self.host?.screen)
        return try XCTUnwrap(self.button(in: screen.view)).title(for: .normal)
    }

    private func button(in view: UIView) -> UIButton? {
        if let button = view as? UIButton, button.accessibilityIdentifier == "actionButton" {
            return button
        }
        return view.subviews.lazy.compactMap { self.button(in: $0) }.first
    }
}

private final class CourseInfoSubmoduleSpy: CourseInfoSubmoduleProtocol {
    private(set) var updatesCount = 0
    private(set) var isEnrolled = false

    func handleControllerAppearance() {}

    func update(with course: Course, viewSource: AnalyticsEvent.CourseViewSource, isOnline: Bool) {
        self.updatesCount += 1
        self.isEnrolled = course.enrolled
    }
}

/// The course lists and the widget listen to these updates and drop a course without enrollment.
private final class DataBackUpdateServiceSpy: DataBackUpdateServiceProtocol {
    weak var delegate: DataBackUpdateServiceDelegate?
    private(set) var lostCoursesIDs: [Course.IdType] = []

    func triggerEnrollmentUpdate(retrievedCourse: Course) {
        if !retrievedCourse.enrolled {
            self.lostCoursesIDs.append(retrievedCourse.id)
        }
    }

    func triggerProgressUpdate(unit: Stepic.Unit.IdType, triggerRecursive: Bool) {}

    func triggerProgressUpdate(section: Section.IdType, triggerRecursive: Bool) {}

    func triggerProgressUpdate(course: Course.IdType) {}

    func triggerProfileUpdate(updatedProfile: Profile) {}

    func triggerCourseIsFavoriteUpdate(retrievedCourse: Course) {}

    func triggerCourseIsArchivedUpdate(retrievedCourse: Course) {}

    func triggerUserCourseUpdate(updatedUserCourse: UserCourse) {}

    func triggerVisitedCourseListUpdate() {}

    func triggerWishlistUpdate(coursesIDs: [Course.IdType]) {}

    func triggerDownloadsUpdated() {}
}
