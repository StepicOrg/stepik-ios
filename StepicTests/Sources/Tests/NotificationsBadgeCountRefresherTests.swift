import Nimble
import PromiseKit
@testable import Stepic
import XCTest

final class NotificationsBadgeCountRefresherTests: XCTestCase {
    private enum OfflineError: Error {
        case notConnected
    }

    func testReactivationOfflineKeepsLastCount() {
        let setCounts = self.refresh(onFailure: .keepLastCount, fetchResult: .init(error: OfflineError.notConnected))

        expect(setCounts).to(beEmpty())
    }

    func testLaunchOfflineResetsCount() {
        let setCounts = self.refresh(onFailure: .reset, fetchResult: .init(error: OfflineError.notConnected))

        expect(setCounts) == [0]
    }

    func testReactivationSetsFetchedCount() {
        let setCounts = self.refresh(onFailure: .keepLastCount, fetchResult: .value(5))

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

        self.wait(for: refresher.refresh(onFailure: .keepLastCount))

        expect(didFetch) == false
        expect(setCounts) == [0]
    }

    func testLateLaunchFailureDoesNotOverwriteNewerCount() {
        let launch = Promise<Int>.pending()
        let setCounts = self.refreshLaunchThenReactivation(launch: launch.promise) {
            launch.resolver.reject(OfflineError.notConnected)
        }

        expect(setCounts) == [5]
    }

    func testLateLaunchSuccessDoesNotOverwriteNewerCount() {
        let launch = Promise<Int>.pending()
        let setCounts = self.refreshLaunchThenReactivation(launch: launch.promise) {
            launch.resolver.fulfill(2)
        }

        expect(setCounts) == [5]
    }

    // MARK: Private helpers

    /// Starts the launch refresh, then a reactivation refresh that finishes with 5, then finishes the launch request.
    private func refreshLaunchThenReactivation(launch: Promise<Int>, finishLaunch: () -> Void) -> [Int] {
        let reactivation = Promise<Int>.pending()
        var pendingFetches = [launch, reactivation.promise]
        var setCounts = [Int]()
        let refresher = NotificationsBadgeCountRefresher(
            isAuthorized: { true },
            fetchTotalCount: { pendingFetches.removeFirst() },
            setCount: { setCounts.append($0) }
        )

        let launchRefresh = refresher.refresh(onFailure: .reset)
        let reactivationRefresh = refresher.refresh(onFailure: .keepLastCount)

        reactivation.resolver.fulfill(5)
        self.wait(for: reactivationRefresh)
        finishLaunch()
        self.wait(for: launchRefresh)

        return setCounts
    }


    private func refresh(
        onFailure failurePolicy: NotificationsBadgeCountRefresher.FailurePolicy,
        fetchResult: Promise<Int>
    ) -> [Int] {
        var setCounts = [Int]()
        let refresher = NotificationsBadgeCountRefresher(
            isAuthorized: { true },
            fetchTotalCount: { fetchResult },
            setCount: { setCounts.append($0) }
        )

        self.wait(for: refresher.refresh(onFailure: failurePolicy))

        return setCounts
    }

    private func wait(for guarantee: Guarantee<Void>) {
        let completion = self.expectation(description: "Badge count refresh completes")
        guarantee.done { completion.fulfill() }
        self.wait(for: [completion], timeout: 1)
    }
}
