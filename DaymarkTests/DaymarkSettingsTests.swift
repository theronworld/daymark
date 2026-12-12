import Foundation
import XCTest
@testable import Daymark

@MainActor
final class DaymarkSettingsTests: XCTestCase {
    func testDefaultCanvasSettings() {
        let suiteName = "DaymarkSettingsTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = DaymarkSettings(defaults: defaults)
        XCTAssertEqual(settings.textStyle, .dark)
        XCTAssertFalse(settings.showCanvasBackdrop)
        XCTAssertNil(settings.selectedWallpaperID)
        XCTAssertEqual(settings.desktopIconSpace, .auto)
        XCTAssertEqual(settings.userName, "")
        XCTAssertTrue(settings.showRemindersOnCanvas)
        XCTAssertTrue(settings.showCalendarOnCanvas)
        XCTAssertFalse(settings.hasAppliedInitialWallpaper)
        XCTAssertTrue(DaymarkSettings.Defaults.launchAtLoginByDefault)
        XCTAssertFalse(settings.hasConfiguredLaunchAtLogin)
    }

    func testCanvasSettingsChangeAndReset() {
        let suiteName = "DaymarkSettingsReset-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = DaymarkSettings(defaults: defaults)
        settings.textStyle = .light
        settings.showCanvasBackdrop = true
        settings.selectedWallpaperID = "washi-cream"
        settings.desktopIconSpace = .twoColumns
        settings.userName = "Alex"
        settings.showRemindersOnCanvas = false
        settings.showCalendarOnCanvas = false
        settings.hasAppliedInitialWallpaper = true

        XCTAssertEqual(settings.textStyle, .light)
        XCTAssertTrue(settings.showCanvasBackdrop)
        XCTAssertEqual(settings.selectedWallpaperID, "washi-cream")
        XCTAssertEqual(settings.desktopIconSpace, .twoColumns)
        XCTAssertEqual(settings.userName, "Alex")
        XCTAssertFalse(settings.showRemindersOnCanvas)
        XCTAssertFalse(settings.showCalendarOnCanvas)
        XCTAssertTrue(settings.hasAppliedInitialWallpaper)

        XCTAssertEqual(settings.canvasPayload.textStyle, .light)
        XCTAssertTrue(settings.canvasPayload.showCanvasBackdrop)
        XCTAssertEqual(settings.canvasPayload.userName, "Alex")
        XCTAssertFalse(settings.canvasPayload.showRemindersOnCanvas)
        XCTAssertFalse(settings.canvasPayload.showCalendarOnCanvas)

        settings.resetCanvasDefaults()
        XCTAssertEqual(settings.textStyle, .dark)
        XCTAssertFalse(settings.showCanvasBackdrop)
        XCTAssertEqual(settings.selectedWallpaperID, "washi-cream")
        XCTAssertEqual(settings.desktopIconSpace, .auto)
        XCTAssertEqual(settings.userName, "Alex")
        XCTAssertTrue(settings.showRemindersOnCanvas)
        XCTAssertTrue(settings.showCalendarOnCanvas)
        XCTAssertTrue(DaymarkSettings.Defaults.launchAtLoginByDefault)
        XCTAssertFalse(settings.hasConfiguredLaunchAtLogin)
    }
}
