import AppKit
import CoreGraphics
import Foundation
import XCTest
@testable import Daymark

@MainActor
private final class MockPermanentWallpaperController: PermanentWallpaperControlling {
    var screens: [NSScreen]
    var currentURLs: [ObjectIdentifier: URL] = [:]
    var setCalls: [(screen: NSScreen, url: URL)] = []
    var bundledURLs: [String: URL] = [:]
    var bundledUserDirs: [URL] = []

    init(screens: [NSScreen]) {
        self.screens = screens
    }

    func allScreens() -> [NSScreen] {
        screens
    }

    func currentDesktopImageURL(for screen: NSScreen) -> URL? {
        currentURLs[ObjectIdentifier(screen)]
    }

    func setDesktopImageURL(
        _ url: URL,
        for screen: NSScreen,
        options: [NSWorkspace.DesktopImageOptionKey: Any]
    ) throws {
        currentURLs[ObjectIdentifier(screen)] = url
        setCalls.append((screen, url))
    }

    func bundledWallpaperURL(for preset: WallpaperPreset) -> URL? {
        if let sourceURL = preset.sourceURL {
            return sourceURL
        }
        return bundledURLs[preset.id]
    }

    func bundledUserWallpaperDirectories() -> [URL] {
        bundledUserDirs
    }
}

@MainActor
final class DesktopWallpaperManagerTests: XCTestCase {
    private func writeSolidTestPNG(color: NSColor, to url: URL) throws {
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: 32,
            pixelsHigh: 32,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        color.setFill()
        NSRect(x: 0, y: 0, width: 32, height: 32).fill()
        NSGraphicsContext.restoreGraphicsState()
        try rep.representation(using: .png, properties: [:])!.write(to: url)
    }

    func testDefaultInitialPresetPicksWashiCreamIfPresentOrFallsBackToFirstAvailable() throws {
        guard let screen = NSScreen.screens.first else { return }

        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("DaymarkDefaultWallpaper-\(UUID().uuidString)", isDirectory: true)
        let bundleWallpapersDir = tempRoot.appendingPathComponent("Wallpapers", isDirectory: true)
        let storageDir = tempRoot.appendingPathComponent("Storage", isDirectory: true)
        let userDir = tempRoot.appendingPathComponent("UserWallpapers", isDirectory: true)
        try FileManager.default.createDirectory(at: bundleWallpapersDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let mock = MockPermanentWallpaperController(screens: [screen])
        mock.bundledUserDirs = [bundleWallpapersDir]

        let manager = DesktopWallpaperManager(
            controller: mock,
            storageDirectory: storageDir,
            userWallpapersDirectory: userDir
        )

        XCTAssertNil(manager.defaultInitialPreset())

        let alphaURL = bundleWallpapersDir.appendingPathComponent("Alpha.png")
        try writeSolidTestPNG(color: NSColor(srgbRed: 0.12, green: 0.14, blue: 0.18, alpha: 1), to: alphaURL)
        XCTAssertEqual(manager.defaultInitialPreset()?.filename, "Alpha.png")

        let washiURL = bundleWallpapersDir.appendingPathComponent("washi-cream.png")
        try writeSolidTestPNG(color: NSColor(srgbRed: 0.95, green: 0.93, blue: 0.89, alpha: 1), to: washiURL)
        XCTAssertEqual(manager.defaultInitialPreset()?.filename, "washi-cream.png")
    }

    func testApplyPresetCopiesPermanentlyAndSetsRecommendedTextStyle() throws {
        guard let screen = NSScreen.screens.first else { return }

        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("DaymarkPermPreset-\(UUID().uuidString)", isDirectory: true)
        let bundleDir = tempRoot.appendingPathComponent("Bundle", isDirectory: true)
        let storageDir = tempRoot.appendingPathComponent("Storage", isDirectory: true)
        let userDir = tempRoot.appendingPathComponent("UserWallpapers", isDirectory: true)
        try FileManager.default.createDirectory(at: bundleDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let suiteName = "DaymarkPermPresetDefaults-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let bundledFile = bundleDir.appendingPathComponent("midnight-slate.png")
        try writeSolidTestPNG(color: NSColor(srgbRed: 0.08, green: 0.10, blue: 0.14, alpha: 1), to: bundledFile)

        let nightPreset = WallpaperPreset(
            id: "user:midnight-slate.png",
            name: "midnight-slate",
            filename: "midnight-slate.png",
            category: .user,
            sourceURL: bundledFile,
            recommendedTextStyle: .light,
            previewHex: "#141414"
        )

        let mock = MockPermanentWallpaperController(screens: [screen])
        mock.bundledUserDirs = [bundleDir]

        let settings = DaymarkSettings(defaults: defaults)
        XCTAssertEqual(settings.textStyle, .dark)

        var manager: DesktopWallpaperManager? = DesktopWallpaperManager(
            controller: mock,
            storageDirectory: storageDir,
            userWallpapersDirectory: userDir
        )
        let applied = manager?.applyPreset(nightPreset, settings: settings) ?? false
        XCTAssertTrue(applied)
        XCTAssertEqual(settings.selectedWallpaperID, nightPreset.id)
        XCTAssertEqual(settings.textStyle, .light)

        let expectedPersistentURL = storageDir.appendingPathComponent(nightPreset.filename)
        XCTAssertTrue(FileManager.default.fileExists(atPath: expectedPersistentURL.path))
        XCTAssertEqual(mock.currentDesktopImageURL(for: screen), expectedPersistentURL)

        // Deallocating manager (simulating app quit) keeps persistent wallpaper file intact
        manager = nil
        XCTAssertTrue(FileManager.default.fileExists(atPath: expectedPersistentURL.path))
    }

    func testUserWallpapersPreservesExactFilenamesAndIgnoresTextFiles() throws {
        guard let screen = NSScreen.screens.first else { return }

        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("DaymarkUserWallpapers-\(UUID().uuidString)", isDirectory: true)
        let bundleMyDir = tempRoot.appendingPathComponent("BundleMy", isDirectory: true)
        let localMyDir = tempRoot.appendingPathComponent("LocalMy", isDirectory: true)
        let storageDir = tempRoot.appendingPathComponent("Storage", isDirectory: true)
        try FileManager.default.createDirectory(at: bundleMyDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: localMyDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let suiteName = "DaymarkUserWallpapersDefaults-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        try "ignore me".write(to: bundleMyDir.appendingPathComponent("README.txt"), atomically: true, encoding: .utf8)
        let firstURL = bundleMyDir.appendingPathComponent("Golden Horizon.png")
        try writeSolidTestPNG(color: NSColor(srgbRed: 0.95, green: 0.94, blue: 0.90, alpha: 1), to: firstURL)

        let secondSourceURL = tempRoot.appendingPathComponent("Midnight Peak.png")
        try writeSolidTestPNG(color: NSColor(srgbRed: 0.08, green: 0.10, blue: 0.14, alpha: 1), to: secondSourceURL)

        let mock = MockPermanentWallpaperController(screens: [screen])
        mock.bundledUserDirs = [bundleMyDir]
        let settings = DaymarkSettings(defaults: defaults)
        let manager = DesktopWallpaperManager(
            controller: mock,
            storageDirectory: storageDir,
            userWallpapersDirectory: localMyDir
        )

        let initialUserWallpapers = manager.userWallpapers()
        XCTAssertEqual(initialUserWallpapers.map(\.name), ["Golden Horizon"])
        XCTAssertEqual(initialUserWallpapers.first?.recommendedTextStyle, .dark)

        XCTAssertTrue(manager.applyCustomImage(at: secondSourceURL, settings: settings))
        XCTAssertEqual(settings.selectedWallpaperID, "user:Midnight Peak.png")
        XCTAssertEqual(settings.textStyle, .light)

        let afterAdd = manager.userWallpapers()
        XCTAssertEqual(afterAdd.map(\.name), ["Golden Horizon", "Midnight Peak"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: localMyDir.appendingPathComponent("Midnight Peak.png").path))
    }

    func testWallpaperPromptPurchaseLinkIsValidURL() {
        let url = DaymarkWallpaperPromptLink.purchaseURL
        XCTAssertEqual(url?.absoluteString, "https://superprofile.bio/vp/daymarkprompt")
        XCTAssertEqual(url?.scheme, "https")
    }
}
