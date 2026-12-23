import FirebaseCore
import FirebaseMessaging
import IQKeyboardManagerSwift
import MediaPlayer
import Presentr
import PromiseKit
import SVProgressHUD
import UIKit

@UIApplicationMain
class AppDelegate: UIResponder, UIApplicationDelegate, SceneLifecycleHandling {
    private lazy var userNotificationsCenterHandler = UserNotificationsCenterDelegate(
        responseHandler: self.notificationsService
    )
    lazy var notificationsRegistrationService: NotificationsRegistrationServiceProtocol =
        NotificationsRegistrationService()
    private lazy var notificationsService = NotificationsService(scheduleNavigation: self.scheduleNavigation)
    private lazy var notificationPermissionStatusSettingsObserver = NotificationPermissionStatusSettingsObserver()
    private lazy var branchService = BranchService(scheduleNavigation: self.scheduleNavigation)
    private lazy var coursePurchaseReminder: CoursePurchaseReminderProtocol = CoursePurchaseReminder.default
    private lazy var userCoursesObserver: UserCoursesObserverProtocol = UserCoursesObserver()
    private lazy var visitedCoursesCleaner: VisitedCoursesCleanerProtocol = VisitedCoursesCleaner()
    private lazy var analyticsStorageManager: AnalyticsStorageManagerProtocol = AnalyticsStorageManager.default
    private lazy var analytics: Analytics = StepikAnalytics.shared

    private lazy var widgetService = WidgetService()

    let externalInputGate = ExternalInputGate()
    lazy var externalInputHandler: ExternalInputHandling = ExternalInputHandler(
        branchService: self.branchService,
        widgetService: self.widgetService
    )

    /// Delivers navigation from inputs that reach the app delegate (notification taps, Branch sessions)
    /// through `externalInputGate`, after the interface is ready.
    private lazy var scheduleNavigation: (@escaping () -> Void) -> Void = { [externalInputGate] navigation in
        Task { @MainActor in
            externalInputGate.enqueue(navigation)
        }
    }

    private var applicationDidBecomeActiveAfterLaunch = true
    private let notificationsBadgeCountRefresher = NotificationsBadgeCountRefresher.default
    private var sceneWillEnterForegroundAfterLaunch = true

    // MARK: - Initializing the App

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        FLEXManager.setup()

        AnalyticsHelper.sharedHelper.setupAnalytics()
        if let bundleIdentifier = Bundle.main.bundleIdentifier {
            AnalyticsUserProperties.shared.setApplicationID(id: bundleIdentifier)
        }
        AnalyticsUserProperties.shared.updateUserID()
        AnalyticsUserProperties.shared.updateIsDarkModeEnabled()
        AnalyticsUserProperties.shared.updateAccessibilityFontScale()
        AnalyticsUserProperties.shared.updateAccessibilityIsVoiceOverRunning()

        NotificationsBadgesManager.shared.setup()

        RemoteConfig.shared.setup()
        RemoteConfig.shared.loadingDoneCallback = {
            ApplicationThemeService().registerDefaultTheme()
        }

        SVProgressHUD.setMinimumDismissTimeInterval(0.5)
        SVProgressHUD.setDefaultMaskType(SVProgressHUDMaskType.clear)
        SVProgressHUD.setDefaultStyle(SVProgressHUDStyle.light)
        SVProgressHUD.setHapticsEnabled(true)

        if !AudioManager.shared.initAudioSession() {
            print("Could not initialize audio session")
        }

//        ApplicationDelegate.shared.application(
//            application,
//            didFinishLaunchingWithOptions: launchOptions
//        )

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(self.messagingRegistrationTokenDidRefresh),
            name: .MessagingRegistrationTokenRefreshed,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(self.didBadgeUpdate(_:)),
            name: .badgeUpdated,
            object: nil
        )

        ExecutionQueues.sharedQueues.setUpQueueObservers()
        ExecutionQueues.sharedQueues.recoverQueuesFromPersistentStore()
        ExecutionQueues.sharedQueues.executeConnectionAvailableQueue()

        IQKeyboardManager.shared.enable = true
        IQKeyboardManager.shared.shouldResignOnTouchOutside = true
        IQKeyboardManager.shared.keyboardDistanceFromTextField = 24
        IQKeyboardManager.shared.enableAutoToolbar = false

        if !DefaultsContainer.launch.didLaunch {
            DefaultsContainer.launch.initStartVersion()
            AnalyticsUserProperties.shared.setPushPermissionStatus(.notDetermined)
            self.analytics.send(.applicationDidLaunchFirstTime)
        }
        ActiveSplitTestsContainer.setActiveTestsGroups()

        self.notificationsRegistrationService.renewDeviceToken()
        LocalNotificationsMigrator().migrateIfNeeded()
        self.notificationsService.handleLaunchOptions(launchOptions)
        self.userNotificationsCenterHandler.attachNotificationDelegate()
        self.notificationPermissionStatusSettingsObserver.observe()

        self.notificationsBadgeCountRefresher.refresh()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(self.didChangeOrientation),
            name: UIDevice.orientationDidChangeNotification,
            object: nil
        )

        self.branchService.setup(launchOptions: launchOptions)

        IAPService.shared.startObservingPayments()

        // With the scene lifecycle the launch options contain no URL, user activity or quick action:
        // `SceneDelegate` receives them in the scene connection options.
        return true
    }

    // MARK: - Responding to App Life-Cycle Events

    func handleSceneDidConnect(notificationUserInfo: [AnyHashable: Any]?) {
        self.notificationsService.reportApplicationLaunch(notificationUserInfo: notificationUserInfo)
        // The theme is applied to the scene's windows, which do not exist in `didFinishLaunchingWithOptions`.
        ApplicationThemeService().registerDefaultTheme()
        // The interface orientation comes from the scene, so it is unknown in `didFinishLaunchingWithOptions`.
        self.didChangeOrientation()
    }

    func handleSceneWillEnterForeground() {
        // Unlike `applicationWillEnterForeground`, the scene event is also sent on launch,
        // where `didFinishLaunchingWithOptions` has already renewed the token.
        if self.sceneWillEnterForegroundAfterLaunch {
            self.sceneWillEnterForegroundAfterLaunch = false
            return
        }

        self.notificationsRegistrationService.renewDeviceToken()
    }

    func handleSceneDidBecomeActive() {
        self.analytics.send(.applicationDidBecomeActive)

        // `didFinishLaunchingWithOptions` has already requested the count for the first activation.
        if !self.applicationDidBecomeActiveAfterLaunch {
            self.notificationsBadgeCountRefresher.refresh()
        }

        MarketingSubscriptionService.default.retryPendingUpdate()

        self.notificationsService.removeRetentionLocalNotifications()
        self.coursePurchaseReminder.updateAllPurchaseNotifications()

        self.userCoursesObserver.startObserving()
        self.visitedCoursesCleaner.addObserves()

        IAPService.shared.prefetchProducts()

        if #available(iOS 14.0, *) {
            self.widgetService.startIndexingContent(force: self.applicationDidBecomeActiveAfterLaunch)

            let widgetAddedEvent = AmplitudeAnalyticsEvent.homeScreenWidgetAdded(
                size: self.widgetService.getLastWidgetSize()
            )
            if self.widgetService.getIsWidgetAdded() && !self.analyticsStorageManager.didSend(widgetAddedEvent) {
                self.analytics.send(widgetAddedEvent)
                self.analyticsStorageManager.send(widgetAddedEvent)
            }
        }

        self.applicationDidBecomeActiveAfterLaunch = false
    }

    func handleSceneWillResignActive() {
        self.notificationsService.scheduleRetentionLocalNotifications()
        self.userCoursesObserver.stopObserving()
        self.visitedCoursesCleaner.removeObservers()

        if #available(iOS 14.0, *) {
            self.widgetService.stopIndexingContent()
        }
    }

    func applicationWillTerminate(_ application: UIApplication) {
        IAPService.shared.stopObservingPayments()
    }

    // MARK: - Responding to Environment Changes

    func applicationDidReceiveMemoryWarning(_ application: UIApplication) {
        CoreDataHelper.shared.context.refreshAllObjects()
    }

    // MARK: - Downloading Data in the Background

    func application(
        _ application: UIApplication,
        handleEventsForBackgroundURLSession identifier: String,
        completionHandler: @escaping () -> Void
    ) {
        print("completed background task with id: \(identifier)")
        completionHandler()
    }

    // MARK: - Handling Notifications -

    func application(
        _ application: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        self.notificationsRegistrationService.handleDeviceToken(deviceToken)
    }

    func application(
        _ application: UIApplication,
        didFailToRegisterForRemoteNotificationsWithError error: Error
    ) {
        self.notificationsRegistrationService.handleRegistrationError(error)
    }

    func application(
        _ application: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any]
    ) {
        self.notificationsService.handleRemoteNotification(with: userInfo)
    }

    func application(_ application: UIApplication, didReceive notification: UILocalNotification) {
        self.notificationsService.handleLocalNotification(with: notification.userInfo)
    }

    // MARK: Private Helpers

    @objc
    private func messagingRegistrationTokenDidRefresh() {
        guard AuthInfo.shared.isAuthorized else {
            return
        }

        Messaging.messaging().token { [weak self] (token, error) in
            if let error = error {
                print("Error fetching FCM token: \(error)")
            } else if let token = token {
                self?.notificationsRegistrationService.registerDevice(token)
            }
        }
    }

    // MARK: - Private API -

    @objc
    private func didBadgeUpdate(_ notification: Foundation.Notification) {
        guard let userInfo = notification.userInfo,
              let value = userInfo["value"] as? Int else {
            return
        }

        UIApplication.shared.applicationIconBadgeNumber = value
    }

    @objc
    private func didChangeOrientation() {
        let interfaceOrientation = DeviceInfo.current.orientation.interface

        // The first device orientation notification may arrive before the scene connects.
        guard interfaceOrientation != .unknown else {
            return
        }

        AnalyticsUserProperties.shared.setScreenOrientation(isPortrait: interfaceOrientation.isPortrait)
    }
}
