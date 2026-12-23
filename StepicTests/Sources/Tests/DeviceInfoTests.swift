@testable import Stepic

import DeviceKit
import Nimble
import UIKit
import XCTest

final class DeviceInfoTests: XCTestCase {
    func testUnknownPhonesWithOrdinaryScreensAreNotSmall() {
        let phones: [(identifier: String, nativeSize: CGSize, diagonal: Double)] = [
            ("iPhone17,5", CGSize(width: 1170, height: 2532), 6.1), // iPhone 16e
            ("iPhone18,3", CGSize(width: 1206, height: 2622), 6.3), // iPhone 17
            ("iPhone18,2", CGSize(width: 1320, height: 2868), 6.9), // iPhone 17 Pro Max
            ("iPhone18,4", CGSize(width: 1260, height: 2736), 6.5), // iPhone Air
            ("iPhone19,4", CGSize(width: 1398, height: 2034), 5.4) // iPhone Duo, outer screen
        ]

        for phone in phones {
            for device in [DeviceKit.Device.unknown(phone.identifier), .simulator(.unknown(phone.identifier))] {
                let deviceInfo = self.makeDeviceInfo(device, nativeSize: phone.nativeSize, scale: 3)

                expect(deviceInfo.diagonal).to(beCloseTo(phone.diagonal, within: 0.1), description: phone.identifier)
                expect(deviceInfo.isSmallDiagonal).to(beFalse(), description: phone.identifier)
            }
        }
    }

    func testUnknownPhonesWithSmallScreensAreSmall() {
        let sizes = [CGSize(width: 640, height: 1136), CGSize(width: 750, height: 1334)]

        for size in sizes {
            let deviceInfo = self.makeDeviceInfo(.unknown("iPhone99,1"), nativeSize: size, scale: 2)

            expect(deviceInfo.isSmallDiagonal).to(beTrue(), description: "\(size)")
        }
    }

    func testUnknownPadIsNotSmall() {
        let deviceInfo = self.makeDeviceInfo(
            .unknown("iPad17,4"),
            nativeSize: CGSize(width: 2064, height: 2752),
            scale: 2,
            isPad: true
        )

        expect(deviceInfo.diagonal).to(beCloseTo(13, within: 0.1))
        expect(deviceInfo.isSmallDiagonal) == false
    }

    func testKnownDevicesKeepDeviceKitDiagonal() {
        let devices: [(device: DeviceKit.Device, diagonal: Double, isSmall: Bool)] = [
            (.iPhoneSE, 4, true),
            (.iPhoneSE3, 4.7, true),
            (.simulator(.iPhoneSE3), 4.7, true),
            (.iPhone13Mini, 5.4, false),
            (.iPhone16, 6.1, false)
        ]

        for (device, diagonal, isSmall) in devices {
            // The screen size contradicts the model to prove that it is ignored.
            let deviceInfo = self.makeDeviceInfo(device, nativeSize: CGSize(width: 1, height: 1), scale: 3)

            expect(deviceInfo.diagonal).to(equal(diagonal), description: "\(device)")
            expect(deviceInfo.isSmallDiagonal).to(equal(isSmall), description: "\(device)")
        }
    }

    @MainActor
    func testReadsMainScreenOfCurrentDevice() {
        let screen = DeviceInfo.Screen.main

        expect(screen.nativeSize) == UIScreen.main.nativeBounds.size
        expect(DeviceInfo.current.diagonal) > 0
    }

    private func makeDeviceInfo(
        _ device: DeviceKit.Device,
        nativeSize: CGSize,
        scale: CGFloat,
        isPad: Bool = false
    ) -> DeviceInfo {
        DeviceInfo(
            currentDevice: device,
            screenProvider: { DeviceInfo.Screen(nativeSize: nativeSize, scale: scale, isPad: isPad) }
        )
    }
}
