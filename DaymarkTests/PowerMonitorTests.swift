import Foundation
import XCTest
@testable import Daymark

final class PowerMonitorTests: XCTestCase {
    func testConvertCGWindowRectToAppKitPrimaryAndSecondary() {
        let primaryHeight: CGFloat = 900

        let cgFullscreenPrimary = CGRect(x: 0, y: 0, width: 1440, height: 900)
        XCTAssertEqual(
            PowerMonitor.convertCGWindowRectToAppKit(cgFullscreenPrimary, primaryScreenHeight: primaryHeight),
            NSRect(x: 0, y: 0, width: 1440, height: 900)
        )

        let cgMaximized = CGRect(x: 0, y: 25, width: 1440, height: 815)
        XCTAssertEqual(
            PowerMonitor.convertCGWindowRectToAppKit(cgMaximized, primaryScreenHeight: primaryHeight),
            NSRect(x: 0, y: 60, width: 1440, height: 815)
        )

        let cgSecondaryRight = CGRect(x: 1440, y: 0, width: 1920, height: 1080)
        XCTAssertEqual(
            PowerMonitor.convertCGWindowRectToAppKit(cgSecondaryRight, primaryScreenHeight: primaryHeight),
            NSRect(x: 1440, y: -180, width: 1920, height: 1080)
        )
    }

    func testIsFrameCovered() {
        let visibleFrame = NSRect(x: 0, y: 60, width: 1440, height: 815)

        XCTAssertFalse(PowerMonitor.isFrameCovered(visibleFrame, by: []))
        XCTAssertFalse(PowerMonitor.isFrameCovered(visibleFrame, by: [NSRect(x: 0, y: 60, width: 720, height: 815)]))

        // Two side-by-side windows covering visibleFrame completely
        let leftHalf = NSRect(x: 0, y: 60, width: 720, height: 815)
        let rightHalf = NSRect(x: 720, y: 60, width: 720, height: 815)
        XCTAssertTrue(PowerMonitor.isFrameCovered(visibleFrame, by: [leftHalf, rightHalf]))

        // Maximized single window
        XCTAssertTrue(PowerMonitor.isFrameCovered(visibleFrame, by: [visibleFrame]))
    }
}
