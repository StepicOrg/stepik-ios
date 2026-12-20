import Foundation
import PromiseKit

/// Updates the unread notifications count from the API.
///
/// The app does not read the count back from the icon badge: on iOS 27 `UIApplication.applicationIconBadgeNumber`
/// blocks the main thread waiting for the notifications daemon.
///
/// Only the latest refresh may change the count: a slower earlier request that finishes last is ignored.
/// Call `refresh` on the main thread; its completions run on the main queue.
final class NotificationsBadgeCountRefresher {
    enum FailurePolicy {
        /// The count is unknown, for example at launch: show no badge.
        case reset
        /// Keep the last known count, for example when the app returns to the foreground offline.
        case keepLastCount
    }

    private let isAuthorized: () -> Bool
    private let fetchTotalCount: () -> Promise<Int>
    private let setCount: (Int) -> Void

    private var latestRefreshID = 0

    init(
        isAuthorized: @escaping () -> Bool,
        fetchTotalCount: @escaping () -> Promise<Int>,
        setCount: @escaping (Int) -> Void
    ) {
        self.isAuthorized = isAuthorized
        self.fetchTotalCount = fetchTotalCount
        self.setCount = setCount
    }

    @discardableResult
    func refresh(onFailure failurePolicy: FailurePolicy) -> Guarantee<Void> {
        self.latestRefreshID += 1
        let refreshID = self.latestRefreshID

        guard self.isAuthorized() else {
            self.setCount(0)
            return .value(())
        }

        return self.fetchTotalCount().done { totalCount in
            guard refreshID == self.latestRefreshID else {
                return
            }

            self.setCount(totalCount)
        }.recover { error in
            guard refreshID == self.latestRefreshID else {
                return
            }

            print("notifications: unable to fetch badges count, error = \(error)")

            switch failurePolicy {
            case .reset:
                self.setCount(0)
            case .keepLastCount:
                break
            }
        }
    }
}

extension NotificationsBadgeCountRefresher {
    static var `default`: NotificationsBadgeCountRefresher {
        NotificationsBadgeCountRefresher(
            isAuthorized: { AuthInfo.shared.isAuthorized },
            fetchTotalCount: { ApiDataDownloader.notificationsStatusAPI.retrieve().map(\.totalCount) },
            setCount: { NotificationsBadgesManager.shared.set(number: $0) }
        )
    }
}
