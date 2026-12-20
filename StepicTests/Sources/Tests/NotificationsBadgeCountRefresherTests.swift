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

    // MARK: Private helpers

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
