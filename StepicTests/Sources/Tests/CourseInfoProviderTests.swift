@testable import Stepic

import Nimble
import PromiseKit
import SwiftyJSON
import XCTest

@MainActor
final class CourseInfoProviderTests: XCTestCase {
    private let purchases = FailingCoursePurchasesNetworkServiceStub()
    private let mobileTiers = MobileTiersRepositorySpy()
    private var courses: [Course] = []

    override func tearDown() {
        self.courses.forEach(CoreDataHelper.shared.context.delete)
        self.courses = []
        super.tearDown()
    }

    func testPaidShowcaseLoadsWithoutPurchasesAndPrices() {
        let course = self.makePaidCourse(kind: "showcase")

        expect(self.fetchRemote(course)?.id) == course.id
        expect(self.purchases.fetchesCount) == 0
        expect(self.mobileTiers.fetchesCount) == 0
    }

    func testPaidPlainCourseStillRequiresPurchases() {
        expect(self.fetchRemote(self.makePaidCourse(kind: "plain")) == nil) == true
        expect(self.purchases.fetchesCount) == 1
    }

    // MARK: Helpers

    private func fetchRemote(_ course: Course) -> Course? {
        var fetchedCourse: Course?
        let expectation = self.expectation(description: "The course request is finished")
        self.makeProvider(course: course)
            .fetchRemote()
            .done { fetchedCourse = $0 }
            .ensure { expectation.fulfill() }
            .cauterize()
        self.wait(for: [expectation], timeout: 5)
        return fetchedCourse
    }

    private func makePaidCourse(kind: String) -> Course {
        var json = TestData.courseWithoutDefaultPromoCode
        json["is_paid"].bool = true
        json["product_kind"].string = kind
        json["progress"] = .null
        json["review_summary"] = .null
        let course = Course(json: json)
        course.enrolled = false
        self.courses.append(course)
        return course
    }

    private func makeProvider(course: Course) -> CourseInfoProvider {
        CourseInfoProvider(
            courseID: course.id,
            coursesPersistenceService: CoursesPersistenceService(),
            coursesNetworkService: CoursesNetworkServiceStub(course: course),
            progressesPersistenceService: ProgressesPersistenceService(),
            progressesNetworkService: ProgressesNetworkService(progressesAPI: ProgressesAPI()),
            reviewSummariesPersistenceService: CourseReviewSummariesPersistenceService(),
            reviewSummariesNetworkService: CourseReviewSummariesNetworkService(
                courseReviewSummariesAPI: CourseReviewSummariesAPI()
            ),
            coursePurchasesPersistenceService: CoursePurchasesPersistenceService(),
            coursePurchasesNetworkService: self.purchases,
            userCoursesNetworkService: UserCoursesNetworkService(userCoursesAPI: UserCoursesAPI()),
            promoCodesNetworkService: PromoCodesNetworkService(promoCodesAPI: PromoCodesAPI()),
            wishlistRepository: WishlistRepository.default,
            mobileTiersRepository: self.mobileTiers
        )
    }
}

// MARK: - Stubs

private final class CoursesNetworkServiceStub: CoursesNetworkServiceProtocol {
    private let course: Course

    init(course: Course) {
        self.course = course
    }

    func fetch(ids: [Course.IdType]) -> Promise<[Course]> { .value([self.course]) }

    func fetch(id: Course.IdType) -> Promise<Course?> { .value(self.course) }
}

private final class FailingCoursePurchasesNetworkServiceStub: CoursePurchasesNetworkServiceProtocol {
    private(set) var fetchesCount = 0

    func fetch(courseID: Course.IdType) -> Promise<[CoursePurchase]> {
        self.fetchesCount += 1
        return .init(error: URLError(.notConnectedToInternet))
    }
}

private final class MobileTiersRepositorySpy: MobileTiersRepositoryProtocol {
    private(set) var fetchesCount = 0

    func fetch(
        courseID: Course.IdType,
        promoCodeName: String?,
        dataSourceType: DataSourceType
    ) -> Promise<MobileTierPlainObject?> {
        self.fetchesCount += 1
        return .value(nil)
    }

    func fetch(
        coursesIDsWithPromoCodesNames: [(Course.IdType, String?)],
        dataSourceType: DataSourceType
    ) -> Promise<[MobileTierPlainObject]> {
        self.fetchesCount += 1
        return .value([])
    }

    func fetch(courseID: Course.IdType) -> Guarantee<[MobileTier]> {
        self.fetchesCount += 1
        return .value([])
    }

    func checkPromoCode(name: String, courseID: Course.IdType) -> Promise<MobileTierPlainObject?> { .value(nil) }
}
