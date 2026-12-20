import Nimble
import PromiseKit
@testable import Stepic
import XCTest

final class NotificationsBadgeCountRefresherTests: XCTestCase {
    private enum OfflineError: Error {
        case notConnected
    }

    func testFailedRefreshKeepsLastCount() {
        var setCounts = [Int]()
        let refresher = NotificationsBadgeCountRefresher(
            isAuthorized: { true },
            fetchTotalCount: { Promise(error: OfflineError.notConnected) },
            setCount: { setCounts.append($0) }
        )

        self.wait(for: refresher.refresh())

        expect(setCounts).to(beEmpty())
    }

    func testRefreshSetsFetchedCount() {
        var setCounts = [Int]()
        let refresher = NotificationsBadgeCountRefresher(
            isAuthorized: { true },
            fetchTotalCount: { .value(5) },
            setCount: { setCounts.append($0) }
        )

        self.wait(for: refresher.refresh())

        expect(setCounts) == [5]
    }

    func testUnauthorizedUserResetsCountWithoutRequest() {
        var didFetch = false
        var setCounts = [Int]()
        let refresher = NotificationsBadgeCountRefresher(
            isAuthorized: { false },
            fetchTotalCount: {
                didFetch = true
                return .value(5)
            },
            setCount: { setCounts.append($0) }
        )

        self.wait(for: refresher.refresh())

        expect(didFetch) == false
        expect(setCounts) == [0]
    }

    func testLateEarlierRefreshDoesNotOverwriteNewerCount() {
        let earlier = Promise<Int>.pending()
        let later = Promise<Int>.pending()
        var pendingFetches = [earlier.promise, later.promise]
        var setCounts = [Int]()
        let refresher = NotificationsBadgeCountRefresher(
            isAuthorized: { true },
            fetchTotalCount: { pendingFetches.removeFirst() },
            setCount: { setCounts.append($0) }
        )

        let earlierRefresh = refresher.refresh()
        let laterRefresh = refresher.refresh()

        later.resolver.fulfill(5)
        self.wait(for: laterRefresh)
        earlier.resolver.fulfill(2)
        self.wait(for: earlierRefresh)

        expect(setCounts) == [5]
    }

    // MARK: Private helpers

    private func wait(for guarantee: Guarantee<Void>) {
        let completion = self.expectation(description: "Badge count refresh completes")
        guarantee.done { completion.fulfill() }
        self.wait(for: [completion], timeout: 1)
    }
}
