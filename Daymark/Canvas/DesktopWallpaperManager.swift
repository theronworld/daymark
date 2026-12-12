import AppKit
import CoreGraphics
import Foundation
import ImageIO
import os

private let wallpaperLog = Logger(subsystem: "world.theron.daymark", category: "Wallpaper")

enum WallpaperCategory: String, Sendable {
    case user
}

struct WallpaperPreset: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let filename: String
    let category: WallpaperCategory
    let sourceURL: URL?
    let recommendedTextStyle: CanvasTextStyle
    let previewHex: String

    var resourceName: String {
        (filename as NSString).deletingPathExtension
    }

    var resourceExtension: String {
        (filename as NSString).pathExtension
    }

    static let defaultInitialName = "washi-cream"
}

@MainActor
protocol PermanentWallpaperControlling {
    func allScreens() -> [NSScreen]
    func currentDesktopImageURL(for screen: NSScreen) -> URL?
    func setDesktopImageURL(_ url: URL, for screen: NSScreen, options: [NSWorkspace.DesktopImageOptionKey: Any]) throws
    func bundledWallpaperURL(for preset: WallpaperPreset) -> URL?
    func bundledUserWallpaperDirectories() -> [URL]
}

@MainActor
struct WorkspacePermanentWallpaperController: PermanentWallpaperControlling {
    func allScreens() -> [NSScreen] {
        NSScreen.screens
    }

    func currentDesktopImageURL(for screen: NSScreen) -> URL? {
        NSWorkspace.shared.desktopImageURL(for: screen)
    }

    func setDesktopImageURL(
        _ url: URL,
        for screen: NSScreen,
        options: [NSWorkspace.DesktopImageOptionKey: Any]
    ) throws {
        try NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: options)
    }

    func bundledWallpaperURL(for preset: WallpaperPreset) -> URL? {
        if let sourceURL = preset.sourceURL {
            return sourceURL
        }
        return Bundle.main.url(
            forResource: preset.resourceName,
            withExtension: preset.resourceExtension,
            subdirectory: "Wallpapers"
        )
    }

    func bundledUserWallpaperDirectories() -> [URL] {
        guard let resourceURL = Bundle.main.resourceURL else { return [] }
        let wallpapersRoot = resourceURL.appendingPathComponent("Wallpapers", isDirectory: true)
        let myWallpapers = wallpapersRoot.appendingPathComponent("MyWallpapers", isDirectory: true)
        return [myWallpapers, wallpapersRoot]
    }
}

/// Manages permanent macOS desktop wallpaper changes so selected presets and custom images
/// persist in macOS even after Daymark quits, while auto-discovering creator/user wallpapers.
@MainActor
final class DesktopWallpaperManager {
    private static let supportedImageExtensions: Set<String> = [
        "png", "jpg", "jpeg", "heic", "heif", "webp", "tiff", "tif"
    ]

    private let controller: PermanentWallpaperControlling
    private let storageDirectory: URL
    private let userWallpapersDirectory: URL
    private var thumbnailCache: [String: NSImage] = [:]

    init(
        controller: PermanentWallpaperControlling = WorkspacePermanentWallpaperController(),
        storageDirectory: URL? = nil,
        userWallpapersDirectory: URL? = nil
    ) {
        self.controller = controller
        let baseDir = storageDirectory ?? Self.defaultStorageDirectory()
        self.storageDirectory = baseDir
        self.userWallpapersDirectory = userWallpapersDirectory ?? Self.defaultUserWallpapersDirectory()
    }

    static func defaultStorageDirectory() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        return appSupport
            .appendingPathComponent("Daymark", isDirectory: true)
            .appendingPathComponent("Wallpapers", isDirectory: true)
    }

    static func defaultUserWallpapersDirectory() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        return appSupport
            .appendingPathComponent("Daymark", isDirectory: true)
            .appendingPathComponent("MyWallpapers", isDirectory: true)
    }

    var userWallpapersFolderURL: URL {
        try? FileManager.default.createDirectory(at: userWallpapersDirectory, withIntermediateDirectories: true)
        return userWallpapersDirectory
    }

    static var fillScreenOptions: [NSWorkspace.DesktopImageOptionKey: Any] {
        [
            .imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue,
            .allowClipping: true
        ]
    }

    func userWallpapers() -> [WallpaperPreset] {
        var collected: [WallpaperPreset] = []
        var seenFilenames = Set<String>()

        let bundleDirs = controller.bundledUserWallpaperDirectories()
        let searchDirs = bundleDirs + [userWallpapersDirectory]

        for dir in searchDirs {
            guard let files = try? FileManager.default.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]
            ) else {
                continue
            }

            let sorted = files.sorted {
                $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
            }

            for fileURL in sorted {
                let ext = fileURL.pathExtension.lowercased()
                guard Self.supportedImageExtensions.contains(ext) else { continue }
                let filename = fileURL.lastPathComponent
                guard seenFilenames.insert(filename).inserted else { continue }

                let displayName = fileURL.deletingPathExtension().lastPathComponent
                let detectedStyle = Self.recommendedTextStyle(forImageAt: fileURL) ?? .light
                let id = "user:\(filename)"

                collected.append(
                    WallpaperPreset(
                        id: id,
                        name: displayName,
                        filename: filename,
                        category: .user,
                        sourceURL: fileURL,
                        recommendedTextStyle: detectedStyle,
                        previewHex: detectedStyle == .dark ? "#E8E3D9" : "#1A2029"
                    )
                )
            }
        }

        return collected
    }

    func availableWallpapers() -> [WallpaperPreset] {
        userWallpapers()
    }

    func defaultInitialPreset() -> WallpaperPreset? {
        let wallpapers = availableWallpapers()
        return wallpapers.first {
            $0.resourceName.localizedCaseInsensitiveCompare(WallpaperPreset.defaultInitialName) == .orderedSame
        } ?? wallpapers.first
    }

    @discardableResult
    func applyPreset(_ preset: WallpaperPreset, settings: DaymarkSettings) -> Bool {
        guard let sourceURL = preset.sourceURL ?? controller.bundledWallpaperURL(for: preset) else {
            wallpaperLog.error("Wallpaper missing: \(preset.filename, privacy: .public)")
            return false
        }

        let destinationURL: URL
        if sourceURL.deletingLastPathComponent().standardizedFileURL == userWallpapersDirectory.standardizedFileURL {
            destinationURL = sourceURL
        } else {
            destinationURL = storageDirectory.appendingPathComponent(preset.filename, isDirectory: false)
            guard copyFile(from: sourceURL, to: destinationURL, overwrite: true) else {
                return false
            }
        }

        guard applyWallpaperURL(destinationURL) else {
            return false
        }

        settings.selectedWallpaperID = preset.id
        settings.textStyle = Self.recommendedTextStyle(forImageAt: destinationURL) ?? preset.recommendedTextStyle
        return true
    }

    @discardableResult
    func applyCustomImage(at sourceURL: URL, settings: DaymarkSettings) -> Bool {
        let filename = sourceURL.lastPathComponent
        let destinationURL = userWallpapersDirectory.appendingPathComponent(filename, isDirectory: false)

        guard copyFile(from: sourceURL, to: destinationURL, overwrite: true) else {
            return false
        }

        guard applyWallpaperURL(destinationURL) else {
            return false
        }

        thumbnailCache.removeValue(forKey: "user:\(filename)")
        settings.selectedWallpaperID = "user:\(filename)"
        if let style = Self.recommendedTextStyle(forImageAt: destinationURL) {
            settings.textStyle = style
        }
        return true
    }

    @discardableResult
    func matchTextStyleToCurrentMacWallpaper(settings: DaymarkSettings) -> CanvasTextStyle? {
        guard let screen = controller.allScreens().first,
              let url = controller.currentDesktopImageURL(for: screen),
              let style = Self.recommendedTextStyle(forImageAt: url) else {
            return nil
        }
        settings.textStyle = style
        return style
    }

    func thumbnail(for preset: WallpaperPreset, maxPixelSize: CGFloat = 320) -> NSImage? {
        if let cached = thumbnailCache[preset.id] {
            return cached
        }
        guard let url = preset.sourceURL ?? controller.bundledWallpaperURL(for: preset),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return nil
        }

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceCreateThumbnailWithTransform: true
        ]
        guard let cgThumb = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        let image = NSImage(cgImage: cgThumb, size: NSSize(width: cgThumb.width, height: cgThumb.height))
        thumbnailCache[preset.id] = image
        return image
    }

    /// Samples the image luminance to choose Dark or Light overlay ink automatically.
    nonisolated static func recommendedTextStyle(forImageAt url: URL) -> CanvasTextStyle? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 64,
            kCGImageSourceCreateThumbnailWithTransform: true
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }

        let sampleSize = 16
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        var buffer = [UInt8](repeating: 0, count: sampleSize * sampleSize * 4)
        guard let ctx = CGContext(
            data: &buffer,
            width: sampleSize,
            height: sampleSize,
            bitsPerComponent: 8,
            bytesPerRow: sampleSize * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        ctx.interpolationQuality = .medium
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: sampleSize, height: sampleSize))

        var luminanceSum = 0.0
        let pixelCount = sampleSize * sampleSize
        for i in 0..<pixelCount {
            let offset = i * 4
            let r = Double(buffer[offset]) / 255.0
            let g = Double(buffer[offset + 1]) / 255.0
            let b = Double(buffer[offset + 2]) / 255.0
            luminanceSum += (0.2126 * r + 0.7152 * g + 0.0722 * b)
        }

        let avgLuminance = luminanceSum / Double(pixelCount)
        return avgLuminance > 0.54 ? .dark : .light
    }

    // MARK: - Internal

    private func copyFile(from sourceURL: URL, to destinationURL: URL, overwrite: Bool) -> Bool {
        if sourceURL.standardizedFileURL == destinationURL.standardizedFileURL {
            return true
        }
        do {
            try FileManager.default.createDirectory(
                at: destinationURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            if FileManager.default.fileExists(atPath: destinationURL.path) {
                guard overwrite else { return true }
                try FileManager.default.removeItem(at: destinationURL)
            }
            try FileManager.default.copyItem(at: sourceURL, to: destinationURL)
            return true
        } catch {
            wallpaperLog.error("Failed to copy wallpaper file: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    private func applyWallpaperURL(_ url: URL) -> Bool {
        let screens = controller.allScreens()
        guard !screens.isEmpty else { return false }

        var appliedAny = false
        for screen in screens {
            do {
                try controller.setDesktopImageURL(url, for: screen, options: Self.fillScreenOptions)
                appliedAny = true
            } catch {
                wallpaperLog.error("Failed to set wallpaper: \(error.localizedDescription, privacy: .public)")
            }
        }
        return appliedAny
    }
}
