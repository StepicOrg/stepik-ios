import Foundation
import UserNotifications

/// Handles a tapped notification. `NotificationsService` routes it and reports analytics.
protocol NotificationResponseHandling: AnyObject {
    func handleRemoteNotification(with userInfo: NotificationsService.NotificationUserInfo)
    func handleLocalNotification(with userInfo: NotificationsService.NotificationUserInfo?)
}

final class UserNotificationsCenterDelegate: NSObject {
    private let responseHandler: NotificationResponseHandling

    init(responseHandler: NotificationResponseHandling) {
        self.responseHandler = responseHandler
        super.init()
    }

    func attachNotificationDelegate() {
        UNUserNotificationCenter.current().delegate = self
    }
}

extension UserNotificationsCenterDelegate: UNUserNotificationCenterDelegate {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.alert, .sound])
    }

    /// Called for taps both while the app runs and when the tap launches it. With the scene lifecycle
    /// the launch options no longer contain the notification, so this is the only routing path.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let request = response.notification.request
        self.receiveResponse(
            actionIdentifier: response.actionIdentifier,
            isRemote: request.trigger is UNPushNotificationTrigger,
            userInfo: request.content.userInfo,
            completionHandler: completionHandler
        )
    }

    /// The delegate is not guaranteed to be called on the main queue, while the handler reads the application
    /// state, routes in the UI and uses the main queue Core Data context. The completion handler is called
    /// after the handling.
    func receiveResponse(
        actionIdentifier: String,
        isRemote: Bool,
        userInfo: NotificationsService.NotificationUserInfo,
        completionHandler: @escaping () -> Void
    ) {
        Task { @MainActor in
            self.handleResponse(actionIdentifier: actionIdentifier, isRemote: isRemote, userInfo: userInfo)
            completionHandler()
        }
    }

    @MainActor
    func handleResponse(actionIdentifier: String, isRemote: Bool, userInfo: NotificationsService.NotificationUserInfo) {
        guard actionIdentifier == UNNotificationDefaultActionIdentifier else {
            return
        }

        if isRemote {
            self.responseHandler.handleRemoteNotification(with: userInfo)
        } else {
            self.responseHandler.handleLocalNotification(with: userInfo)
        }
    }
}
