@testable import Stepic

import Foundation
import PromiseKit

extension CourseInfoInteractor {
    /// The remote config keeps a weak reference to its values, so the test has to own them.
    static func makeStubbed(
        provider: CourseInfoProviderStub,
        presenter: CourseInfoPresenterProtocol,
        remoteConfigValues: RemoteConfigValuesStub,
        networkReachabilityService: NetworkReachabilityServiceProtocol = NetworkReachabilityServiceStub(),
        dataBackUpdateService: DataBackUpdateServiceProtocol = DataBackUpdateService.default,
        isAuthorized: Bool
    ) -> CourseInfoInteractor {
        CourseInfoInteractor(
            courseID: provider.course.id,
            promoCodeName: nil,
            presenter: presenter,
            provider: provider,
            networkReachabilityService: networkReachabilityService,
            courseSubscriber: CourseSubscriber(),
            coursePurchaseReminder: CoursePurchaseReminder.default,
            userAccountService: UserAccountServiceStub(isAuthorized: isAuthorized),
            adaptiveStorageManager: AdaptiveStorageManager(),
            notificationSuggestionManager: NotificationSuggestionManager(),
            notificationsRegistrationService: NotificationsRegistrationService(
                analytics: .init(source: .courseSubscription)
            ),
            spotlightIndexingService: SpotlightIndexingServiceStub(),
            visitedCourseListPersistenceService: VisitedCourseListPersistenceServiceStub(),
            urlFactory: StepikURLFactory(),
            dataBackUpdateService: dataBackUpdateService,
            iapService: IAPService.shared,
            iapPaymentsCache: IAPPaymentsCache.shared,
            analytics: AnalyticsStub(),
            remoteConfig: RemoteConfig(delegate: remoteConfigValues),
            courseViewSource: .unknown
        )
    }
}

// MARK: - Stubs

final class CourseInfoPresenterSpy: CourseInfoPresenterProtocol {
    private(set) var courseResults: [StepikResult<CourseInfo.CourseLoad.Response.Data>] = []
    private(set) var showcaseCoursesIDs: [Course.IdType] = []
    private(set) var authorizationsCount = 0

    var isCourseShown: Bool {
        self.courseResults.contains { result in
            if case .success = result {
                return true
            }
            return false
        }
    }

    var isRestorePurchaseAvailable: Bool {
        self.courseResults.contains { result in
            if case .success(let data) = result {
                return data.isRestorePurchaseAvailable
            }
            return false
        }
    }

    func presentCourse(response: CourseInfo.CourseLoad.Response) {
        self.courseResults.append(response.result)
    }

    func presentLesson(response: CourseInfo.LessonPresentation.Response) {}

    func presentPersonalDeadlinesSettings(response: CourseInfo.PersonalDeadlinesSettingsPresentation.Response) {}

    func presentExamLesson(response: CourseInfo.ExamLessonPresentation.Response) {}

    func presentCourseSharing(response: CourseInfo.CourseShareAction.Response) {}

    func presentLastStep(response: CourseInfo.LastStepPresentation.Response) {}

    func presentPurchaseModalStartLearning(response: CourseInfo.PurchaseModalStartLearningPresentation.Response) {}

    func presentLessonModuleBuyCourseAction(response: CourseInfo.LessonModuleBuyCourseActionPresentation.Response) {}

    func presentLessonModuleCatalogAction(response: CourseInfo.LessonModuleCatalogPresentation.Response) {}

    func presentLessonModuleWriteReviewAction(response: CourseInfo.LessonModuleWriteReviewPresentation.Response) {}

    func presentPreviewLesson(response: CourseInfo.PreviewLessonPresentation.Response) {}

    func presentCourseRevenue(response: CourseInfo.CourseRevenuePresentation.Response) {}

    func presentAuthorization(response: CourseInfo.AuthorizationPresentation.Response) {
        self.authorizationsCount += 1
    }

    func presentShowcase(response: CourseInfo.ShowcasePresentation.Response) {
        self.showcaseCoursesIDs.append(response.course.id)
    }

    func presentPaidCourseBuying(response: CourseInfo.PaidCourseBuyingPresentation.Response) {}

    func presentPaidCoursePurchaseModal(response: CourseInfo.PaidCoursePurchaseModalPresentation.Response) {}

    func presentPaidCourseRestorePurchaseResult(response: CourseInfo.PaidCourseRestorePurchase.Response) {}

    func presentIAPNotAllowed(response: CourseInfo.IAPNotAllowedPresentation.Response) {}

    func presentIAPReceiptValidationFailed(response: CourseInfo.IAPReceiptValidationFailedPresentation.Response) {}

    func presentIAPPaymentFailed(response: CourseInfo.IAPPaymentFailedPresentation.Response) {}

    func presentWaitingState(response: CourseInfo.BlockingWaitingIndicatorUpdate.Response) {}

    func presentUserCourseActionResult(response: CourseInfo.UserCourseActionPresentation.Response) {}

    func presentWishlistMainActionResult(response: CourseInfo.CourseWishlistMainAction.Response) {}

    func presentCourseContentSearch(response: CourseInfo.CourseContentSearchPresentation.Response) {}
}

final class CourseInfoInteractorStub: CourseInfoInteractorProtocol {
    func doCourseRefresh(request: CourseInfo.CourseLoad.Request) {}

    func doCourseShareAction(request: CourseInfo.CourseShareAction.Request) {}

    func doCourseUnenrollmentAction(request: CourseInfo.CourseUnenrollmentAction.Request) {}

    func doCourseFavoriteAction(request: CourseInfo.CourseFavoriteAction.Request) {}

    func doCourseArchiveAction(request: CourseInfo.CourseArchiveAction.Request) {}

    func doCourseContentSearchPresentation(request: CourseInfo.CourseContentSearchPresentation.Request) {}

    func doWishlistMainAction(request: CourseInfo.CourseWishlistMainAction.Request) {}

    func doMainCourseAction(request: CourseInfo.MainCourseAction.Request) {}

    func doPreviewLessonPresentation(request: CourseInfo.PreviewLessonPresentation.Request) {}

    func doCourseRevenuePresentation(request: CourseInfo.CourseRevenuePresentation.Request) {}

    func doOnlineModeReset(request: CourseInfo.OnlineModeReset.Request) {}

    func doCourseAccessRefresh(request: CourseInfo.CourseAccessRefresh.Request) {}

    func doRegistrationForRemoteNotifications(request: CourseInfo.RemoteNotificationsRegistration.Request) {}

    func doSubmoduleControllerAppearanceUpdate(request: CourseInfo.SubmoduleAppearanceUpdate.Request) {}

    func doSubmodulesRegistration(request: CourseInfo.SubmoduleRegistration.Request) {}

    func doIAPReceiptValidationRetry(request: CourseInfo.IAPReceiptValidationRetry.Request) {}

    func doRestorePurchase(request: CourseInfo.PaidCourseRestorePurchase.Request) {}

    func doPurchaseCourseNotificationUpdate(request: CourseInfo.PurchaseNotificationUpdate.Request) {}
}

final class CourseInfoProviderStub: CourseInfoProviderProtocol {
    let course: Course
    var mobileTier: MobileTierPlainObject?
    /// The answer of the server. By default the course does not change.
    var remoteAnswer: (() -> Promise<Course?>)?
    private(set) var remoteFetchesCount = 0
    private(set) var mobileTierFetchesCount = 0

    init(course: Course) {
        self.course = course
    }

    func fetchCached() -> Promise<Course?> { .value(self.course) }

    func fetchRemote() -> Promise<Course?> {
        self.remoteFetchesCount += 1
        return self.remoteAnswer?() ?? .value(self.course)
    }

    func fetchUserCourse() -> Promise<UserCourse?> { .value(nil) }

    func updateUserCourse(_ userCourse: UserCourse) -> Promise<UserCourse> { .value(userCourse) }

    func checkPromoCode(name: String) -> Promise<PromoCode> { .init(error: URLError(.unknown)) }

    func fetchMobileTier(promoCodeName: String?, dataSourceType: DataSourceType) -> Promise<MobileTierPlainObject?> {
        self.mobileTierFetchesCount += 1
        return .value(self.mobileTier)
    }

    func addCourseToWishlist() -> Promise<Void> { .value(()) }

    func deleteCourseFromWishlist() -> Promise<Void> { .value(()) }
}

final class RemoteConfigValuesStub: RemoteConfigDelegate {
    var values: [RemoteConfig.Key: Any] = [:]

    func remoteConfig(_ remoteConfig: RemoteConfig, configValueForKey key: RemoteConfig.Key) -> Any? {
        self.values[key]
    }
}

final class NetworkReachabilityServiceStub: NetworkReachabilityServiceProtocol {
    private(set) var networkStatus = NetworkReachabilityStatus.reachable
    let connectionType = NetworkReachabilityConnectionType.ethernetOrWiFi
    var isReachable: Bool { self.networkStatus == .reachable }

    private var listener: ((NetworkReachabilityStatus) -> Void)?

    func stopListening() {
        self.listener = nil
    }

    func startListening(onUpdatePerforming listener: @escaping (NetworkReachabilityStatus) -> Void) {
        self.listener = listener
    }

    func update(status: NetworkReachabilityStatus) {
        self.networkStatus = status
        self.listener?(status)
    }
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

private final class SpotlightIndexingServiceStub: SpotlightIndexingServiceProtocol {
    func indexSearchableItems(_ items: [SpotlightSearchableItem]) {}

    func deleteAllSearchableItems() {}
}

private final class VisitedCourseListPersistenceServiceStub: VisitedCourseListPersistenceServiceProtocol {
    func fetch() -> Promise<[Course]> { .value([]) }

    func update(newCachedList: [Course]) {}

    func insert(course: Course) {}
}

private final class AnalyticsStub: Analytics {
    func send(_ event: AnalyticsEvent, forceSend: Bool) {}
}
