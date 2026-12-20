@testable import Stepic

import Nimble
import XCTest

@MainActor
final class ExternalInputGateTests: XCTestCase {
    private let url = URL(string: "https://stepik.org/course/1")

    func testColdLaunchInputWaitsForRootAppearanceAndActiveScene() {
        let gate = ExternalInputGate()
        var deliveries = 0

        gate.enqueue { deliveries += 1 }
        gate.sceneDidBecomeActive()
        expect(deliveries) == 0

        gate.rootDidAppear()
        expect(deliveries) == 1

        gate.sceneDidBecomeActive()
        gate.rootDidAppear()
        expect(deliveries) == 1
    }

    func testColdLaunchInputWaitsForActiveSceneWhenRootAppearsFirst() {
        let gate = ExternalInputGate()
        var deliveries = 0

        gate.enqueue { deliveries += 1 }
        gate.rootDidAppear()
        expect(deliveries) == 0

        gate.sceneDidBecomeActive()
        expect(deliveries) == 1
    }

    func testBackgroundInputWaitsForReactivation() {
        let gate = self.makeReadyGate()
        gate.sceneWillResignActive()
        var deliveries = 0

        gate.enqueue { deliveries += 1 }
        expect(deliveries) == 0

        gate.sceneDidBecomeActive()
        expect(deliveries) == 1
    }

    func testInputIsDeliveredAtOnceWhenInterfaceIsReady() {
        let gate = self.makeReadyGate()
        var deliveries = 0

        expect(gate.enqueue { deliveries += 1 }) == true
        expect(deliveries) == 1
    }

    func testPendingDuplicateIsDroppedAndSameInputCanBeDeliveredAgainLater() throws {
        let url = try XCTUnwrap(self.url)
        let gate = ExternalInputGate()
        var deliveries = 0

        expect(gate.enqueue(key: .url(url)) { deliveries += 1 }) == true
        expect(gate.enqueue(key: .url(url)) { deliveries += 1 }) == false
        gate.rootDidAppear()
        gate.sceneDidBecomeActive()
        expect(deliveries) == 1

        expect(gate.enqueue(key: .url(url)) { deliveries += 1 }) == true
        expect(deliveries) == 2
    }

    func testInputsWithoutKeyAreNotMerged() {
        let gate = ExternalInputGate()
        var deliveries = 0

        gate.enqueue { deliveries += 1 }
        gate.enqueue { deliveries += 1 }
        gate.rootDidAppear()
        gate.sceneDidBecomeActive()

        expect(deliveries) == 2
    }

    func testInputsAreDeliveredInArrivalOrderIncludingOnesEnqueuedDuringDelivery() {
        let gate = ExternalInputGate()
        var deliveries: [Int] = []

        gate.enqueue {
            deliveries.append(1)
            gate.enqueue { deliveries.append(3) }
        }
        gate.enqueue { deliveries.append(2) }
        gate.rootDidAppear()
        gate.sceneDidBecomeActive()

        expect(deliveries) == [1, 2, 3]
    }

    func testDeliveryStopsWhenSceneResignsActiveDuringIt() {
        let gate = ExternalInputGate()
        var deliveries: [Int] = []

        gate.enqueue {
            deliveries.append(1)
            gate.sceneWillResignActive()
        }
        gate.enqueue { deliveries.append(2) }
        gate.rootDidAppear()
        gate.sceneDidBecomeActive()
        expect(deliveries) == [1]

        gate.sceneDidBecomeActive()
        expect(deliveries) == [1, 2]
    }

    func testReconnectedSceneWaitsForNewRootAppearance() {
        let gate = self.makeReadyGate()
        gate.sceneDidDisconnect()
        var deliveries = 0

        gate.enqueue { deliveries += 1 }
        gate.sceneDidBecomeActive()
        expect(deliveries) == 0

        gate.rootDidAppear()
        expect(deliveries) == 1
    }

    private func makeReadyGate() -> ExternalInputGate {
        let gate = ExternalInputGate()
        gate.rootDidAppear()
        gate.sceneDidBecomeActive()
        expect(gate.isReady) == true
        return gate
    }
}
