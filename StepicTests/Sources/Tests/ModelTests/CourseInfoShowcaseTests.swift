@testable import Stepic
import XCTest

final class CourseInfoShowcaseTests: XCTestCase {
    func testShowcaseOverridesEnrollmentAndPurchaseStates() throws {
        let presenter = CourseInfoPresenter(urlFactory: StepikURLFactory())
        let spy = CourseInfoViewSpy()
        presenter.viewController = spy
        for enrolled in [false, true] {
            for flow: CoursePurchaseFlowType in [.web, .iap] {
                let course = Course(json: TestData.courseWithDefaultPromoCode)
                course.productKind = .showcase
                course.enrolled = enrolled
                course.isPaid = true
                course.canBeBought = false
                self.present(course: course, flow: flow, using: presenter)
                let header = try XCTUnwrap(spy.header)
                XCTAssertTrue(header.isShowcase)
                XCTAssertTrue(header.buttonDescription.isEnabled)
                XCTAssertTrue(header.buttonDescription.isCallToAction)
                XCTAssertFalse(header.buttonDescription.isWishlist)
                XCTAssertFalse(header.buttonDescription.isPromo)
                XCTAssertEqual(
                    header.buttonDescription.title,
                    NSLocalizedString("CourseInfoShowcaseOpenInBrowser", comment: "")
                )
                XCTAssertFalse(header.isTryForFreeAvailable)
                XCTAssertFalse(header.isRestorePurchaseAvailable)
                XCTAssertNil(header.purchaseFeedbackText)
            }
        }
    }

    func testPlainAndUnknownKindsKeepOrdinaryCoursePresentation() throws {
        let presenter = CourseInfoPresenter(urlFactory: StepikURLFactory())
        let spy = CourseInfoViewSpy()
        presenter.viewController = spy
        for kind in [nil, "plain", "future_kind"] as [String?] {
            let course = Course(json: TestData.courseWithDefaultPromoCode)
            course.managedProductKind = kind
            course.enrolled = false
            course.isPaid = false
            course.scheduleTypeString = nil
            self.present(course: course, flow: .web, using: presenter)
            let header = try XCTUnwrap(spy.header)
            XCTAssertFalse(header.isShowcase)
            XCTAssertEqual(header.buttonDescription.title, NSLocalizedString("WidgetButtonJoin", comment: ""))
        }
    }

    func testWebsiteUsesCoursePageAndPreservesAttribution() throws {
        let factory = StepikURLFactory()
        let presenter = CourseInfoPresenter(urlFactory: factory)
        let spy = CourseInfoViewSpy()
        presenter.viewController = spy
        presenter.presentCourseWebsite(response: .init(
            courseID: 310_436,
            courseViewSource: .deepLink(url: "https://stepik.org/course/310436?utm_source=first&utm_source=test")
        ))
        let url = try XCTUnwrap(spy.websiteURL)
        XCTAssertEqual(url.path, factory.makeCourse(id: 310_436)?.path)
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(components.queryItems?.first(where: { $0.name == "utm_source" })?.value, "test")
    }

    private func present(course: Course, flow: CoursePurchaseFlowType, using presenter: CourseInfoPresenter) {
        presenter.presentCourse(response: .init(result: .success(.init(
            course: course,
            isWishlistAvailable: true,
            isCourseRevenueAvailable: false,
            coursePurchaseFlow: flow,
            promoCode: nil,
            mobileTier: nil,
            shouldCheckIAPPurchaseSupport: true,
            isSupportedIAPPurchase: false,
            isRestorePurchaseAvailable: true
        ))))
    }
}

private final class CourseInfoViewSpy: CourseInfoViewControllerProtocol {
    var header: CourseInfoHeaderViewModel?
    var websiteURL: URL?

    func displayCourse(viewModel: CourseInfo.CourseLoad.ViewModel) {
        if case .result(let data) = viewModel.state {
            self.header = data
        }
    }

    func displayCourseWebsite(viewModel: CourseInfo.CourseWebsitePresentation.ViewModel) {
        self.websiteURL = viewModel.url
    }

    func displayLesson(viewModel: CourseInfo.LessonPresentation.ViewModel) {}

    func displayPersonalDeadlinesSettings(viewModel: CourseInfo.PersonalDeadlinesSettingsPresentation.ViewModel) {}

    func displayExamLesson(viewModel: CourseInfo.ExamLessonPresentation.ViewModel) {}

    func displayCourseSharing(viewModel: CourseInfo.CourseShareAction.ViewModel) {}

    func displayLastStep(viewModel: CourseInfo.LastStepPresentation.ViewModel) {}

    func displayPurchaseModalStartLearning(viewModel: CourseInfo.PurchaseModalStartLearningPresentation.ViewModel) {}

    func displayLessonModuleBuyCourseAction(viewModel: CourseInfo.LessonModuleBuyCourseActionPresentation.ViewModel) {}

    func displayLessonModuleCatalogAction(viewModel: CourseInfo.LessonModuleCatalogPresentation.ViewModel) {}

    func displayLessonModuleWriteReviewAction(viewModel: CourseInfo.LessonModuleWriteReviewPresentation.ViewModel) {}

    func displayPreviewLesson(viewModel: CourseInfo.PreviewLessonPresentation.ViewModel) {}

    func displayCourseRevenue(viewModel: CourseInfo.CourseRevenuePresentation.ViewModel) {}

    func displayAuthorization(viewModel: CourseInfo.AuthorizationPresentation.ViewModel) {}

    func displayPaidCourseBuying(viewModel: CourseInfo.PaidCourseBuyingPresentation.ViewModel) {}

    func displayPaidCoursePurchaseModal(viewModel: CourseInfo.PaidCoursePurchaseModalPresentation.ViewModel) {}

    func displayPaidCourseRestorePurchaseResult(viewModel: CourseInfo.PaidCourseRestorePurchase.ViewModel) {}

    func displayIAPNotAllowed(viewModel: CourseInfo.IAPNotAllowedPresentation.ViewModel) {}

    func displayIAPReceiptValidationFailed(viewModel: CourseInfo.IAPReceiptValidationFailedPresentation.ViewModel) {}

    func displayIAPPaymentFailed(viewModel: CourseInfo.IAPPaymentFailedPresentation.ViewModel) {}

    func displayBlockingLoadingIndicator(viewModel: CourseInfo.BlockingWaitingIndicatorUpdate.ViewModel) {}

    func displayUserCourseActionResult(viewModel: CourseInfo.UserCourseActionPresentation.ViewModel) {}

    func displayWishlistMainActionResult(viewModel: CourseInfo.CourseWishlistMainAction.ViewModel) {}

    func displayCourseContentSearch(viewModel: CourseInfo.CourseContentSearchPresentation.ViewModel) {}
}
