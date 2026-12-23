import DeviceKit
import UIKit

final class DeviceInfo {
    static var current = DeviceInfo()

    private let currentDevice: DeviceKit.Device
    private let screenProvider: () -> Screen

    init(
        currentDevice: DeviceKit.Device = .current,
        screenProvider: @escaping () -> Screen = { .main }
    ) {
        self.currentDevice = currentDevice
        self.screenProvider = screenProvider
    }

    var isPad: Bool { self.currentDevice.isPad }

    var isPlus: Bool {
        self.currentDevice.isOneOf(DeviceKit.Device.allPlusSizedDevices)
            || self.currentDevice.isOneOf(DeviceKit.Device.allPlusSizedDevices.map({ DeviceKit.Device.simulator($0) }))
    }

    var isXSerie: Bool {
        self.currentDevice.isOneOf(DeviceKit.Device.allDevicesWithSensorHousing)
            || self.currentDevice.isOneOf(DeviceKit.Device.allSimulatorDevicesWithSensorHousing)
    }

    var OSVersion: (major: Int, minor: Int, patch: Int) {
        (
            major: ProcessInfo.processInfo.operatingSystemVersion.majorVersion,
            minor: ProcessInfo.processInfo.operatingSystemVersion.minorVersion,
            patch: ProcessInfo.processInfo.operatingSystemVersion.patchVersion
        )
    }

    /// Screen diagonal in inches.
    ///
    /// DeviceKit returns -1 for models released after its pinned version, so their diagonal is estimated.
    var diagonal: Double {
        let knownDiagonal = self.currentDevice.diagonal
        return knownDiagonal > 0 ? knownDiagonal : self.screenProvider().estimatedDiagonal
    }

    var isSmallDiagonal: Bool { self.diagonal <= 4.7 }

    var deviceInfoString: String {
        "\(self.deviceModelString) \(self.deviceNameString) \(self.systemNameString) \(self.systemVersionString)"
    }

    var deviceModelString: String { self.currentDevice.model ?? "" }

    var deviceNameString: String { self.currentDevice.name ?? "" }

    var systemNameString: String { self.currentDevice.systemName ?? "" }

    var systemVersionString: String { self.currentDevice.systemVersion ?? "" }

    var orientation: (device: UIDeviceOrientation, interface: UIInterfaceOrientation) {
        (
            device: UIDevice.current.orientation,
            interface: SceneWindowProvider.interfaceOrientation(in: UIApplication.shared.connectedScenes)
        )
    }

    struct Screen {
        /// Size in physical pixels. Unlike the size in points, it does not depend on Display Zoom.
        let nativeSize: CGSize
        let scale: CGFloat
        let isPad: Bool

        static var main: Screen {
            let screen = UIScreen.main
            return Screen(
                nativeSize: screen.nativeBounds.size,
                scale: screen.scale,
                isPad: UIDevice.current.userInterfaceIdiom == .pad
            )
        }

        /// Approximate diagonal in inches, based on the typical pixel density of the device family.
        var estimatedDiagonal: Double {
            let pixelsPerInch: CGFloat
            if self.isPad {
                pixelsPerInch = 264
            } else {
                pixelsPerInch = self.scale >= 3 ? 460 : 326
            }
            return Double(hypot(self.nativeSize.width, self.nativeSize.height) / pixelsPerInch)
        }
    }
}
