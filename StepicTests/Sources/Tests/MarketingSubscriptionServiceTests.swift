@testable import Stepic

import Mockingjay
import Nimble
import PromiseKit
import SwiftyJSON
import XCTest

@MainActor
final class MarketingSubscriptionServiceTests: XCTestCase {
    private static let suiteName = "MarketingSubscriptionServiceTests"

    private let userDefaults = UserDefaults(suiteName: suiteName) ?? .standard
    private lazy var profiles = ProfilesNetworkServiceStub()
    private lazy var account = UserAccountServiceStub(user: self.makeUser(joinDate: Date()))
    private var now = Date()

    override func setUp() {
        super.setUp()
        self.userDefaults.removePersistentDomain(forName: Self.suiteName)
    }

    override func tearDown() {
        self.userDefaults.removePersistentDomain(forName: Self.suiteName)
        DebugRemoteConfig.shared.setValue(nil, forKey: .isAuthMarketingAgreementEnabled)
        CoreDataHelper.shared.context.rollback()
        super.tearDown()
    }

    // MARK: Sign-up with a social network

    func testSavesBothChoicesForNewAccount() throws {
        for isSubscribed in [true, false] {
            self.profiles.serverValue = !isSubscribed
            let service = self.makeService()

            service.saveSignUpChoice(isSubscribed: isSubscribed, for: try XCTUnwrap(self.account.currentUser))

            expect(self.profiles.serverValue).toEventually(equal(isSubscribed))
        }
        expect(self.profiles.updatesCount) == 2
    }

    func testDoesNotChangeExistingAccount() {
        self.profiles.serverValue = true
        let user = self.makeUser(joinDate: Date(timeIntervalSinceNow: -3600))
        self.account.currentUser = user
        let service = self.makeService()

        service.saveSignUpChoice(isSubscribed: false, for: user)
        self.waitForRequests(of: service)

        expect(self.profiles.serverValue) == true
        expect(self.profiles.updatesCount) == 0
    }

    func testRetriesFailedUpdateAfterRelaunch() throws {
        self.profiles.failsUpdates = true
        let service = self.makeService()
        service.saveSignUpChoice(isSubscribed: true, for: try XCTUnwrap(self.account.currentUser))
        self.waitForRequests(of: service)
        expect(self.profiles.serverValue) == false
        expect(self.profiles.profile.subscribedForMarketing) == false

        self.profiles.failsUpdates = false
        let relaunchedService = self.makeService()
        relaunchedService.retryPendingUpdate()
        expect(self.profiles.serverValue).toEventually(beTrue())

        // The choice is sent once and does not override later changes.
        self.profiles.serverValue = false
        relaunchedService.retryPendingUpdate()
        self.waitForRequests(of: relaunchedService)
        expect(self.profiles.serverValue) == false
    }

    func testDoesNotRetryForAnotherUserOrOutdatedChoice() throws {
        self.profiles.failsUpdates = true
        let service = self.makeService()
        let user = try XCTUnwrap(self.account.currentUser)
        service.saveSignUpChoice(isSubscribed: true, for: user)
        self.waitForRequests(of: service)
        self.profiles.failsUpdates = false

        self.account.currentUser = self.makeUser(id: 2, joinDate: Date())
        service.retryPendingUpdate()
        self.waitForRequests(of: service)
        expect(self.profiles.serverValue) == false

        self.account.currentUser = user
        self.now = Date(timeIntervalSinceNow: 25 * 60 * 60)
        service.retryPendingUpdate()
        self.waitForRequests(of: service)
        expect(self.profiles.serverValue) == false
    }

    func testNewerChoiceWinsOverUpdateInProgress() throws {
        let service = self.makeService()

        service.saveSignUpChoice(isSubscribed: true, for: try XCTUnwrap(self.account.currentUser))
        let update = service.update(isSubscribed: false, profileID: 10)

        expect(update.isResolved).toEventually(beTrue())
        self.waitForRequests(of: service)
        expect(self.profiles.serverValue) == false
    }

    // MARK: Sign-up with e-mail

    func testSignUpRequestContainsChoiceOnlyIfUserWasAsked() throws {
        let authAPI = AuthAPI()
        for choice in [true, false, nil] as [Bool?] {
            var body: JSON?
            let isSignUpRequest = { (request: URLRequest) -> Bool in
                guard request.url?.path.hasSuffix("/api/users") == true else {
                    return false
                }
                body = request.httpBodyStream.map { JSON(Self.read($0)) } ?? request.httpBody.map { JSON($0) }
                return true
            }
            self.stub(isSignUpRequest, json([:] as [String: Any], status: 201))

            let promise = authAPI.signUpWithAccount(
                firstname: "Name",
                lastname: " ",
                email: "user@example.com",
                password: "password",
                isSubscribedForMarketing: choice
            )
            expect(promise.isFulfilled).toEventually(beTrue(), timeout: .seconds(5))

            let user = try XCTUnwrap(body)["user"]
            expect(user["email"].string) == "user@example.com"
            XCTAssertEqual(user["subscribed_for_marketing"].bool, choice)
            XCTAssertEqual(user["subscribed_for_marketing"].exists(), choice != nil)
        }
    }

    // MARK: Settings

    func testSettingsShowServerValueAndRevertFailedUpdate() {
        self.profiles.serverValue = true
        let presenter = SettingsPresenterSpy()
        let interactor = self.makeSettingsInteractor(presenter: presenter, isFeatureEnabled: true)

        interactor.doSettingsLoad(request: .init())
        XCTAssertNil(presenter.settings.last?.isSubscribedForMarketing)
        expect(presenter.settings.last?.isSubscribedForMarketing).toEventually(beTrue())

        self.profiles.failsUpdates = true
        interactor.doMarketingSubscriptionUpdate(request: .init(isOn: false))
        expect(presenter.updateResults).toEventually(equal([false]))
        expect(presenter.settings.last?.isSubscribedForMarketing) == true

        self.profiles.failsUpdates = false
        interactor.doMarketingSubscriptionUpdate(request: .init(isOn: false))
        expect(presenter.updateResults).toEventually(equal([false, true]))
        expect(presenter.settings.last?.isSubscribedForMarketing) == false
        expect(self.profiles.serverValue) == false
    }

    func testSettingsHideSubscriptionWhenFeatureIsOff() {
        self.profiles.serverValue = true
        let presenter = SettingsPresenterSpy()
        let interactor = self.makeSettingsInteractor(presenter: presenter, isFeatureEnabled: false)

        interactor.doSettingsLoad(request: .init())
        interactor.doMarketingSubscriptionUpdate(request: .init(isOn: false))
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.1))

        expect(presenter.settings.count) == 1
        XCTAssertNil(presenter.settings.last?.isSubscribedForMarketing)
        expect(self.profiles.serverValue) == true
    }

    // MARK: Helpers

    private func makeService() -> MarketingSubscriptionService {
        MarketingSubscriptionService(
            profilesNetworkService: self.profiles,
            userAccountService: self.account,
            userDefaults: self.userDefaults,
            now: { [weak self] in self?.now ?? Date() }
        )
    }

    private func makeUser(id: Int = 1, joinDate: Date) -> User {
        let user = User(json: ["id": id, "profile": id * 10])
        user.joinDate = joinDate
        return user
    }

    /// Requests run one after another, so an additional one finishes last.
    private func waitForRequests(of service: MarketingSubscriptionService) {
        let request = service.fetchIsSubscribed(profileID: 10)
        expect(request.isResolved).toEventually(beTrue())
    }

    private func makeSettingsInteractor(
        presenter: SettingsPresenterSpy,
        isFeatureEnabled: Bool
    ) -> SettingsInteractor {
        DebugRemoteConfig.shared.setValue(
            isFeatureEnabled ? "true" : "false",
            forKey: .isAuthMarketingAgreementEnabled
        )
        return SettingsInteractor(
            presenter: presenter,
            provider: SettingsProvider(
                downloadVideoQualityStorageManager: DownloadVideoQualityStorageManager(),
                streamVideoQualityStorageManager: StreamVideoQualityStorageManager(),
                useCellularDataForDownloadsStorageManager: UseCellularDataForDownloadsStorageManager(),
                contentLanguageService: ContentLanguageService(),
                stepFontSizeStorageManager: StepFontSizeStorageManager(),
                autoplayStorageManager: AutoplayStorageManager(),
                adaptiveStorageManager: AdaptiveStorageManager.shared,
                applicationThemeService: ApplicationThemeService(),
                stepicsNetworkService: StepicsNetworkService(stepicsAPI: StepicsAPI()),
                marketingSubscriptionService: self.makeService(),
                remoteConfig: RemoteConfig.shared
            ),
            analytics: StepikAnalytics.shared,
            userAccountService: self.account,
            downloadsDeletionService: DownloadsDeletionService(),
            dataBackUpdateService: DataBackUpdateService.default
        )
    }

    nonisolated private static func read(_ stream: InputStream) -> Data {
        stream.open()
        defer { stream.close() }

        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 1024)
        while true {
            let readLength = stream.read(&buffer, maxLength: buffer.count)
            guard readLength > 0 else {
                return data
            }
            data.append(buffer, count: readLength)
        }
    }
}

private final class ProfilesNetworkServiceStub: ProfilesNetworkServiceProtocol {
    let profile = Profile(json: ["id": 10])
    var serverValue = false
    var failsUpdates = false
    private(set) var updatesCount = 0

    func fetch(ids: [Profile.IdType]) -> Promise<[Profile]> {
        after(.milliseconds(10)).map {
            self.profile.subscribedForMarketing = self.serverValue
            return [self.profile]
        }
    }

    func fetch(id: Profile.IdType) -> Promise<Profile?> {
        self.fetch(ids: [id]).map(\.first)
    }

    func update(profile: Profile) -> Promise<Profile> {
        let newValue = profile.subscribedForMarketing
        return after(.milliseconds(10)).then { () -> Promise<Profile> in
            guard !self.failsUpdates else {
                return Promise(error: ProfilesNetworkService.Error.updateFailed)
            }
            self.updatesCount += 1
            self.serverValue = newValue
            return .value(profile)
        }
    }
}

private final class UserAccountServiceStub: UserAccountServiceProtocol {
    var currentUser: User?
    var currentUserID: User.IdType? { self.currentUser?.id }
    var isAuthorized: Bool { self.currentUser != nil }

    init(user: User) {
        self.currentUser = user
    }

    func logOut() {}
}

private final class SettingsPresenterSpy: SettingsPresenterProtocol {
    private(set) var settings: [Settings.SettingsData] = []
    private(set) var updateResults: [Bool] = []

    func presentSettings(response: Settings.SettingsLoad.Response) {
        self.settings.append(response.data)
    }

    func presentMarketingSubscriptionUpdateResult(response: Settings.MarketingSubscriptionUpdate.Response) {
        self.updateResults.append(response.isSuccessful)
    }

    func presentDownloadVideoQualitySetting(response: Settings.DownloadVideoQualitySettingPresentation.Response) {}
    func presentStreamVideoQualitySetting(response: Settings.StreamVideoQualitySettingPresentation.Response) {}
    func presentApplicationThemeSetting(response: Settings.ApplicationThemeSettingPresentation.Response) {}
    func presentContentLanguageSetting(response: Settings.ContentLanguageSettingPresentation.Response) {}
    func presentStepFontSizeSetting(response: Settings.StepFontSizeSettingPresentation.Response) {}
    func presentDeleteAllContentResult(response: Settings.DeleteAllContent.Response) {}
    func presentDeleteUserAccount(response: Settings.DeleteUserAccountPresentation.Response) {}
    func presentWaitingState(response: Settings.BlockingWaitingIndicatorUpdate.Response) {}
    func presentDismiss(response: Settings.DismissPresentation.Response) {}
}
