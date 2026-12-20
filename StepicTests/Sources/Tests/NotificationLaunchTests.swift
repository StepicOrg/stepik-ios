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

    func testHandlesResponseReceivedOffMainQueueOnMainThreadBeforeCompletion() async {
        let handler = NotificationResponseHandlerSpy()
        let delegate = UserNotificationsCenterDelegate(responseHandler: handler)
        let completed = self.expectation(description: "completion handler")
        let objects = UnsafeTransfer(value: (delegate: delegate, handler: handler))

        DispatchQueue.global().async {
            objects.value.delegate.receiveResponse(
                actionIdentifier: UNNotificationDefaultActionIdentifier,
                isRemote: true,
                userInfo: ["type": "achievement-progresses"],
                completionHandler: {
                    objects.value.handler.recordCompletion()
                    completed.fulfill()
                }
            )
        }
        await self.fulfillment(of: [completed], timeout: 5)

        expect(handler.calls) == ["remote", "completion"]
        expect(handler.callsOnMainThread) == [true, true]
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

    func testReportsTappedNotificationAtOnceAndSchedulesItsNavigation() {
        let analytics = AnalyticsSpy()
        var scheduledNavigations: [() -> Void] = []
        let service = NotificationsService(
            analytics: analytics,
            scheduleNavigation: { scheduledNavigations.append($0) }
        )

        service.handleLocalNotification(
            with: [
                LocalNotificationsService.PayloadKey.notificationName.rawValue: "StreakLocalNotification",
                NotificationsService.PayloadKey.streakType.rawValue: "new"
            ]
        )

        // The tap is reported in the application state of the tap, the screen is opened later.
        expect(analytics.events.map(\.name)) == [AmplitudeAnalyticsEvent.streakNotificationClicked(type: "new").name]
        expect(scheduledNavigations).to(haveCount(1))
    }
}

private final class NotificationResponseHandlerSpy: NotificationResponseHandling {
    private(set) var remoteNotificationTypes: [String?] = []
    private(set) var localNotificationsCount = 0
    private(set) var calls: [String] = []
    private(set) var callsOnMainThread: [Bool] = []

    func handleRemoteNotification(with userInfo: NotificationsService.NotificationUserInfo) {
        self.record("remote")
        self.remoteNotificationTypes.append(userInfo["type"] as? String)
    }

    func handleLocalNotification(with userInfo: NotificationsService.NotificationUserInfo?) {
        self.record("local")
        self.localNotificationsCount += 1
    }

    func recordCompletion() {
        self.record("completion")
    }

    private func record(_ call: String) {
        self.calls.append(call)
        self.callsOnMainThread.append(Thread.isMainThread)
    }
}

/// Hands objects to the background queue that imitates the notification center's delegate queue.
/// Safe because the test reads them again only after the completion handler has run.
private struct UnsafeTransfer<Value>: @unchecked Sendable {
    let value: Value
}

private final class AnalyticsSpy: Analytics {
    private(set) var events: [AnalyticsEvent] = []

    func send(_ event: AnalyticsEvent, forceSend: Bool) {
        self.events.append(event)
    }
}
