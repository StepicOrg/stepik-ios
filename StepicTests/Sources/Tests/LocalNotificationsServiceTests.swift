@testable import Stepic

import Nimble
import UserNotifications
import XCTest

final class LocalNotificationsServiceTests: XCTestCase {
    private let center = UserNotificationCenterStub()
    /// The shared queue may still wait for the real notification service after the launch of the host app.
    private let queue = DispatchQueue(label: "LocalNotificationsServiceTests")

    override func tearDown() {
        self.center.unblock()
        super.tearDown()
    }

    /// The system calls wait for the notification service, which can take minutes after the device starts.
    func testRemovingDoesNotWaitForNotificationService() {
        let service = NotificationsService(
            localNotificationsService: LocalNotificationsService(notificationCenter: self.center, queue: self.queue)
        )
        self.center.block()

        let start = Date()
        service.removeRetentionLocalNotifications()
        service.removeAllLocalNotifications()
        expect(Date().timeIntervalSince(start)) < 0.5

        self.center.unblock()
        expect(self.center.calls).toEventually(
            equal([
                "removePending RetentionLocalNotification_nextDay,RetentionLocalNotification_thirdDay",
                "removeDelivered RetentionLocalNotification_nextDay,RetentionLocalNotification_thirdDay",
                "removeAllPending",
                "removeAllDelivered"
            ]),
            timeout: .seconds(5)
        )
    }

    /// A removal that runs after the scheduling would delete the new notification.
    func testReschedulingRemovesOldNotificationBeforeAddingNewOne() {
        let service = NotificationsService(
            localNotificationsService: LocalNotificationsService(notificationCenter: self.center, queue: self.queue)
        )
        let notification = RetentionLocalNotification(retention: .thirdDay)

        service.scheduleLocalNotification(notification)
        service.removeLocalNotifications(identifiers: [notification.identifier])

        expect(self.center.calls).toEventually(
            equal([
                "removePending \(notification.identifier)",
                "removeDelivered \(notification.identifier)",
                "add \(notification.identifier)",
                "removePending \(notification.identifier)",
                "removeDelivered \(notification.identifier)"
            ]),
            timeout: .seconds(5)
        )
    }

    func testReadingSeesPreviousRemoval() {
        let service = LocalNotificationsService(notificationCenter: self.center, queue: self.queue)

        service.removeNotifications(identifiers: ["id"])
        _ = service.getAllNotifications()

        expect(self.center.calls).toEventually(contain("getPending"), timeout: .seconds(5))
        expect(self.center.calls.prefix(2)) == ["removePending id", "removeDelivered id"]
    }
}

/// Records the calls. While blocked, removals wait like the system ones do when the service does not respond.
private final class UserNotificationCenterStub: UserNotificationCenterProtocol {
    private let condition = NSCondition()
    private var isBlocked = false
    private var recordedCalls: [String] = []

    var calls: [String] {
        self.condition.lock()
        defer { self.condition.unlock() }
        return self.recordedCalls
    }

    func block() {
        self.condition.lock()
        self.isBlocked = true
        self.condition.unlock()
    }

    func unblock() {
        self.condition.lock()
        self.isBlocked = false
        self.condition.broadcast()
        self.condition.unlock()
    }

    func removeAllPendingNotificationRequests() {
        self.recordWhenUnblocked("removeAllPending")
    }

    func removeAllDeliveredNotifications() {
        self.recordWhenUnblocked("removeAllDelivered")
    }

    func removePendingNotificationRequests(withIdentifiers identifiers: [String]) {
        self.recordWhenUnblocked("removePending \(identifiers.joined(separator: ","))")
    }

    func removeDeliveredNotifications(withIdentifiers identifiers: [String]) {
        self.recordWhenUnblocked("removeDelivered \(identifiers.joined(separator: ","))")
    }

    func getPendingNotificationRequests(completionHandler: @escaping @Sendable ([UNNotificationRequest]) -> Void) {
        self.recordWhenUnblocked("getPending")
        completionHandler([])
    }

    func getDeliveredNotifications(completionHandler: @escaping @Sendable ([UNNotification]) -> Void) {
        self.recordWhenUnblocked("getDelivered")
        completionHandler([])
    }

    func add(_ request: UNNotificationRequest, withCompletionHandler completionHandler: (@Sendable (Error?) -> Void)?) {
        self.recordWhenUnblocked("add \(request.identifier)")
        completionHandler?(nil)
    }

    private func recordWhenUnblocked(_ call: String) {
        self.condition.lock()
        // The limit keeps the main thread from hanging for good if a removal runs on it.
        let deadline = Date(timeIntervalSinceNow: 1)
        while self.isBlocked, self.condition.wait(until: deadline) {}
        self.recordedCalls.append(call)
        self.condition.unlock()
    }
}
