@testable import Stepic

import Nimble
import UserNotifications
import XCTest

@MainActor
final class NotificationLaunchTests: XCTestCase {
    func testRoutesTappedRemoteNotificationOnce() {
        let handler = NotificationResponseHandlerSpy()
        let delegate = UserNotificationsCenterDelegate(responseHandler: handler)

        delegate.handleResponse(
            actionIdentifier: UNNotificationDefaultActionIdentifier,
            isRemote: true,
            userInfo: ["type": "achievement-progresses"]
        )

        expect(handler.remoteNotificationTypes) == ["achievement-progresses"]
        expect(handler.localNotificationsCount) == 0
    }

    func testRoutesTappedLocalNotificationOnce() {
        let handler = NotificationResponseHandlerSpy()
        let delegate = UserNotificationsCenterDelegate(responseHandler: handler)

        delegate.handleResponse(actionIdentifier: UNNotificationDefaultActionIdentifier, isRemote: false, userInfo: [:])

        expect(handler.remoteNotificationTypes).to(beEmpty())
        expect(handler.localNotificationsCount) == 1
    }

    func testIgnoresDismissedNotification() {
        let handler = NotificationResponseHandlerSpy()
        let delegate = UserNotificationsCenterDelegate(responseHandler: handler)

        delegate.handleResponse(actionIdentifier: UNNotificationDismissActionIdentifier, isRemote: true, userInfo: [:])

        expect(handler.remoteNotificationTypes).to(beEmpty())
        expect(handler.localNotificationsCount) == 0
    }

    func testReportsLaunchFromNotificationOnce() {
        let analytics = AnalyticsSpy()
        let service = NotificationsService(analytics: analytics)

        service.reportApplicationLaunch(notificationUserInfo: ["type": "achievement-progresses"])
        service.reportApplicationLaunch(notificationUserInfo: nil)

        let sessionStarts = analytics.events.filter { $0.name == "Session start" }
        expect(sessionStarts).to(haveCount(1))
        expect(sessionStarts.first?.parameters?["notification_type"] as? String) == "achievement-progresses"
    }
}

private final class NotificationResponseHandlerSpy: NotificationResponseHandling {
    private(set) var remoteNotificationTypes: [String?] = []
    private(set) var localNotificationsCount = 0

    func handleRemoteNotification(with userInfo: NotificationsService.NotificationUserInfo) {
        self.remoteNotificationTypes.append(userInfo["type"] as? String)
    }

    func handleLocalNotification(with userInfo: NotificationsService.NotificationUserInfo?) {
        self.localNotificationsCount += 1
    }
}

private final class AnalyticsSpy: Analytics {
    private(set) var events: [AnalyticsEvent] = []

    func send(_ event: AnalyticsEvent, forceSend: Bool) {
        self.events.append(event)
    }
}
