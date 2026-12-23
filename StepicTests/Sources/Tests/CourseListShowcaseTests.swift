@testable import Stepic

import Nimble
import PromiseKit
import SwiftyJSON
import XCTest

@MainActor
final class CourseListShowcaseTests: XCTestCase {
    private let presenterSpy = CourseListPresenterSpy()
    private let outputSpy = CourseListOutputSpy()
    private var courses: [Course] = []

    override func tearDown() {
        self.courses.forEach(CoreDataHelper.shared.context.delete)
        self.courses = []
        super.tearDown()
    }

    func testEnrolledShowcaseOpensCourseInfoFromButtonAndCard() throws {
        try self.expectActions(kind: "showcase", isAuthorized: true, button: .info, card: .info)
    }

    func testShowcaseOpensCourseInfoWithoutAuthorization() throws {
        try self.expectActions(kind: "showcase", isAuthorized: false, button: .info, card: .info)
    }

    func testEnrolledPlainCourseKeepsItsActions() throws {
        try self.expectActions(kind: "plain", isAuthorized: true, button: .lastStep, card: .syllabus)
    }

    // MARK: Helpers

    private func expectActions(
        kind: String,
        isAuthorized: Bool,
        button: CourseListOutputSpy.Screen,
        card: CourseListOutputSpy.Screen
    ) throws {
        let course = self.makeEnrolledCourse(kind: kind)
        let interactor = self.makeInteractor(course: course, isAuthorized: isAuthorized)
        interactor.doCoursesFetch(request: .init())
        expect(self.presenterSpy.identifiers).toEventually(haveCount(1), timeout: .seconds(5))
        let identifier = try XCTUnwrap(self.presenterSpy.identifiers.first)

        interactor.doPrimaryAction(request: .init(viewModelUniqueIdentifier: identifier))
        expect(self.outputSpy.screens) == [button]
        expect(self.presenterSpy.isWaiting) == false

        interactor.doMainAction(request: .init(viewModelUniqueIdentifier: identifier))
        expect(self.outputSpy.screens) == [button, card]
        expect(self.presenterSpy.isWaiting) == false
    }

    private func makeEnrolledCourse(kind: String) -> Course {
        var json = TestData.courseWithoutDefaultPromoCode
        json["product_kind"].string = kind
        let course = Course(json: json)
        course.enrolled = true
        self.courses.append(course)
        return course
    }

    private func makeInteractor(course: Course, isAuthorized: Bool) -> CourseListInteractor {
        let interactor = CourseListInteractor(
            presenter: self.presenterSpy,
            provider: CourseListProviderStub(course: course),
            adaptiveStorageManager: AdaptiveStorageManager(),
            courseSubscriber: CourseSubscriber(),
            userAccountService: UserAccountServiceStub(isAuthorized: isAuthorized),
            personalDeadlinesService: PersonalDeadlinesService(),
            courseListDataBackUpdateService: CourseListDataBackUpdateServiceStub(),
            analytics: AnalyticsStub(),
            courseViewSource: .unknown,
            remoteConfig: .shared
        )
        interactor.moduleOutput = self.outputSpy
        return interactor
    }
}

// MARK: - Stubs

private final class CourseListPresenterSpy: CourseListPresenterProtocol {
    private(set) var identifiers: [UniqueIdentifierType] = []
    private(set) var isWaiting = false

    func presentCourses(response: CourseList.CoursesLoad.Response) {
        self.identifiers = response.result.fetchedCourses.courses.map(\.0)
    }

    func presentNextCourses(response: CourseList.NextCoursesLoad.Response) {}

    func presentWaitingState(response: CourseList.BlockingWaitingIndicatorUpdate.Response) {
        self.isWaiting = !response.shouldDismiss
    }
}

private final class CourseListOutputSpy: CourseListOutputProtocol {
    enum Screen {
        case info
        case syllabus
        case lastStep
        case authorization
    }

    private(set) var screens: [Screen] = []

    func presentCourseInfo(course: Course, viewSource: AnalyticsEvent.CourseViewSource) {
        self.screens.append(.info)
    }

    func presentCourseSyllabus(course: Course, viewSource: AnalyticsEvent.CourseViewSource) {
        self.screens.append(.syllabus)
    }

    func presentLastStep(
        course: Course,
        isAdaptive: Bool,
        source: AnalyticsEvent.CourseContinueSource,
        viewSource: AnalyticsEvent.CourseViewSource
    ) {
        self.screens.append(.lastStep)
    }

    func presentAuthorization() {
        self.screens.append(.authorization)
    }

    func presentPaidCourseInfo(course: Course) {}

    func presentSimilarAuthors(_ ids: [User.IdType]) {}

    func presentSimilarCourseLists(_ ids: [CourseListModel.IdType]) {}

    func presentEmptyState(sourceModule: CourseListInputProtocol) {}

    func presentError(sourceModule: CourseListInputProtocol) {}

    func presentLoadedState(sourceModule: CourseListInputProtocol) {}
}

private final class CourseListProviderStub: CourseListProviderProtocol {
    private let course: Course

    init(course: Course) {
        self.course = course
    }

    func fetchCached() -> Promise<([Course], Meta)> { .value(([self.course], .oneAndOnlyPage)) }

    func fetchRemote(page: Int, filterQuery: CourseListFilterQuery?) -> Promise<([Course], Meta)> {
        self.fetchCached()
    }

    func cache(courses: [Course]) {}

    func fetchCachedCourseList() -> Guarantee<CourseListModel?> { .value(nil) }

    func fetchWishlist() -> Guarantee<[Course.IdType]> { .value([]) }
}

private final class CourseListDataBackUpdateServiceStub: CourseListDataBackUpdateServiceProtocol {
    weak var delegate: CourseListDataBackUpdateServiceDelegate?
}

private final class UserAccountServiceStub: UserAccountServiceProtocol {
    let currentUser: User? = nil
    let currentUserID: User.IdType? = nil
    let isAuthorized: Bool

    init(isAuthorized: Bool) {
        self.isAuthorized = isAuthorized
    }

    func logOut() {}
}

private final class AnalyticsStub: Analytics {
    func send(_ event: AnalyticsEvent, forceSend: Bool) {}
}
