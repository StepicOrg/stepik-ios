import PromiseKit
import UserNotifications

/// The part of `UNUserNotificationCenter` used for local notifications.
protocol UserNotificationCenterProtocol: AnyObject {
    func removeAllPendingNotificationRequests()
    func removeAllDeliveredNotifications()
    func removePendingNotificationRequests(withIdentifiers identifiers: [String])
    func removeDeliveredNotifications(withIdentifiers identifiers: [String])
    func getPendingNotificationRequests(completionHandler: @escaping @Sendable ([UNNotificationRequest]) -> Void)
    func getDeliveredNotifications(completionHandler: @escaping @Sendable ([UNNotification]) -> Void)
    func add(_ request: UNNotificationRequest, withCompletionHandler completionHandler: (@Sendable (Error?) -> Void)?)
}

extension UNUserNotificationCenter: UserNotificationCenterProtocol {}

final class LocalNotificationsService {
    /// The removals wait for the system service, which can take minutes after the device starts, so they must not run
    /// on the main thread. The queue is serial and shared by all instances to keep the order of the calls:
    /// a late removal would delete a notification scheduled after it.
    static let sharedQueue = DispatchQueue(label: "LocalNotificationsService", qos: .userInitiated)

    private let notificationCenter: UserNotificationCenterProtocol
    private let queue: DispatchQueue

    init(
        notificationCenter: UserNotificationCenterProtocol = UNUserNotificationCenter.current(),
        queue: DispatchQueue = LocalNotificationsService.sharedQueue
    ) {
        self.notificationCenter = notificationCenter
        self.queue = queue
    }

    // MARK: - Getting Notifications -

    /// Returns a list of all notification requests that are scheduled and waiting to be delivered and
    /// a list of the app’s notifications that are still displayed in Notification Center.
    func getAllNotifications() -> Guarantee<(pending: [UNNotificationRequest], delivered: [UNNotification])> {
        Guarantee { seal in
            when(
                fulfilled:
                self.getPendingNotificationRequests(),
                self.getDeliveredNotifications()
            ).done { result in
                seal((pending: result.0, delivered: result.1))
            }.cauterize()
        }
    }

    private func getPendingNotificationRequests() -> Guarantee<[UNNotificationRequest]> {
        Guarantee { seal in
            self.queue.async {
                self.notificationCenter.getPendingNotificationRequests { seal($0) }
            }
        }
    }

    private func getDeliveredNotifications() -> Guarantee<[UNNotification]> {
        Guarantee { seal in
            self.queue.async {
                self.notificationCenter.getDeliveredNotifications { seal($0) }
            }
        }
    }

    // MARK: - Cancelling Notifications -

    func removeAllNotifications() {
        self.queue.async {
            self.notificationCenter.removeAllPendingNotificationRequests()
            self.notificationCenter.removeAllDeliveredNotifications()
        }
    }

    func removeNotifications(identifiers: [String]) {
        if identifiers.isEmpty {
            return
        }

        self.queue.async {
            self.notificationCenter.removePendingNotificationRequests(withIdentifiers: identifiers)
            self.notificationCenter.removeDeliveredNotifications(withIdentifiers: identifiers)
        }
    }

    // MARK: - Scheduling Notifications -

    func scheduleNotification(_ localNotification: LocalNotificationProtocol) -> Promise<Void> {
        Promise { seal in
            guard let notificationTrigger = localNotification.trigger else {
                throw Error.badContentProvider
            }

            guard self.isFireDateValid(notificationTrigger.nextTriggerDate) else {
                throw Error.badFireDate
            }

            let request = UNNotificationRequest(
                identifier: localNotification.identifier,
                content: self.makeNotificationContent(localNotification: localNotification),
                trigger: notificationTrigger
            )

            self.queue.async {
                self.notificationCenter.add(
                    request,
                    withCompletionHandler: { error in
                        seal.resolve(error)
                    }
                )
            }
        }
    }

    func isNotificationExists(identifier: String) -> Guarantee<Bool> {
        Guarantee { seal in
            self.getAllNotifications().done { (pending, delivered) in
                if pending.contains(where: { $0.identifier == identifier }) {
                    return seal(true)
                }

                if delivered.contains(where: { $0.request.identifier == identifier }) {
                    return seal(true)
                }

                seal(false)
            }
        }
    }

    private func makeNotificationContent(localNotification: LocalNotificationProtocol) -> UNNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = localNotification.title
        content.body = localNotification.body
        content.sound = localNotification.sound

        var userInfo = localNotification.userInfo
        userInfo.merge([
            PayloadKey.notificationName.rawValue: localNotification.identifier,
            PayloadKey.title.rawValue: localNotification.title,
            PayloadKey.body.rawValue: localNotification.body
        ])
        content.userInfo = userInfo

        return content
    }

    /// Checks that `fireDate` is valid.
    ///
    /// - Parameters:
    ///   - fireDate: The Date object to be checked.
    /// - Returns: `true` if the `fireDate` exists and it in the future, otherwise false.
    private func isFireDateValid(_ fireDate: Date?) -> Bool {
        if let fireDate = fireDate {
            return fireDate.compare(Date()) == .orderedDescending
        } else {
            return false
        }
    }

    // MARK: - Types -

    enum PayloadKey: String {
        case notificationName = "LocalNotificationServiceKey"
        case title
        case body
    }

    enum Error: Swift.Error {
        case badContentProvider
        case badFireDate
    }
}
