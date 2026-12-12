import AppKit
import Foundation
import Observation

enum CanvasTextStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    case dark
    case light

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .dark: return "Dark Text"
        case .light: return "Light Text"
        }
    }
}

struct CanvasSettingsPayload: Sendable, Equatable, Codable {
    let textStyle: CanvasTextStyle
    let showCanvasBackdrop: Bool
    let desktopIconSpace: DesktopIconSpace
    let userName: String
    let showRemindersOnCanvas: Bool
    let showCalendarOnCanvas: Bool
}

@MainActor
@Observable
final class DaymarkSettings {
    enum Defaults {
        static let textStyle: CanvasTextStyle = .dark
        static let showCanvasBackdrop: Bool = false
        static let desktopIconSpace: DesktopIconSpace = .auto
        static let userName: String = ""
        static let showRemindersOnCanvas: Bool = true
        static let showCalendarOnCanvas: Bool = true
        static let hasCompletedOnboarding: Bool = false
        static let hasAppliedInitialWallpaper: Bool = false
        static let launchAtLoginByDefault: Bool = true
    }

    private enum Keys {
        static let textStyle = "daymark.canvas.textStyle"
        static let showCanvasBackdrop = "daymark.canvas.showBackdrop"
        static let selectedWallpaperID = "daymark.canvas.selectedWallpaperID"
        static let desktopIconSpace = "daymark.canvas.desktopIconSpace"
        static let userName = "daymark.app.userName"
        static let showRemindersOnCanvas = "daymark.canvas.showReminders"
        static let showCalendarOnCanvas = "daymark.canvas.showCalendar"
        static let hasCompletedOnboarding = "daymark.app.hasCompletedOnboarding"
        static let hasAppliedInitialWallpaper = "daymark.app.hasAppliedInitialWallpaper"
        static let hasConfiguredLaunchAtLogin = "daymark.app.hasConfiguredLaunchAtLogin"
    }

    private let defaults: UserDefaults

    var onCanvasSettingsChanged: ((CanvasSettingsPayload) -> Void)?

    var textStyle: CanvasTextStyle {
        didSet {
            guard oldValue != textStyle else { return }
            defaults.set(textStyle.rawValue, forKey: Keys.textStyle)
            notifyCanvasSettingsChanged()
        }
    }

    var showCanvasBackdrop: Bool {
        didSet {
            guard oldValue != showCanvasBackdrop else { return }
            defaults.set(showCanvasBackdrop, forKey: Keys.showCanvasBackdrop)
            notifyCanvasSettingsChanged()
        }
    }

    var selectedWallpaperID: String? {
        didSet {
            guard oldValue != selectedWallpaperID else { return }
            if let selectedWallpaperID {
                defaults.set(selectedWallpaperID, forKey: Keys.selectedWallpaperID)
            } else {
                defaults.removeObject(forKey: Keys.selectedWallpaperID)
            }
        }
    }

    var desktopIconSpace: DesktopIconSpace {
        didSet {
            guard oldValue != desktopIconSpace else { return }
            defaults.set(desktopIconSpace.rawValue, forKey: Keys.desktopIconSpace)
            notifyCanvasSettingsChanged()
        }
    }

    var userName: String {
        didSet {
            guard oldValue != userName else { return }
            defaults.set(userName, forKey: Keys.userName)
            notifyCanvasSettingsChanged()
        }
    }

    var showRemindersOnCanvas: Bool {
        didSet {
            guard oldValue != showRemindersOnCanvas else { return }
            defaults.set(showRemindersOnCanvas, forKey: Keys.showRemindersOnCanvas)
            notifyCanvasSettingsChanged()
        }
    }

    var showCalendarOnCanvas: Bool {
        didSet {
            guard oldValue != showCalendarOnCanvas else { return }
            defaults.set(showCalendarOnCanvas, forKey: Keys.showCalendarOnCanvas)
            notifyCanvasSettingsChanged()
        }
    }

    var hasCompletedOnboarding: Bool {
        didSet {
            guard oldValue != hasCompletedOnboarding else { return }
            defaults.set(hasCompletedOnboarding, forKey: Keys.hasCompletedOnboarding)
        }
    }

    var hasAppliedInitialWallpaper: Bool {
        didSet {
            guard oldValue != hasAppliedInitialWallpaper else { return }
            defaults.set(hasAppliedInitialWallpaper, forKey: Keys.hasAppliedInitialWallpaper)
        }
    }

    var hasConfiguredLaunchAtLogin: Bool {
        didSet {
            guard oldValue != hasConfiguredLaunchAtLogin else { return }
            defaults.set(hasConfiguredLaunchAtLogin, forKey: Keys.hasConfiguredLaunchAtLogin)
        }
    }

    var canvasPayload: CanvasSettingsPayload {
        CanvasSettingsPayload(
            textStyle: textStyle,
            showCanvasBackdrop: showCanvasBackdrop,
            desktopIconSpace: desktopIconSpace,
            userName: userName,
            showRemindersOnCanvas: showRemindersOnCanvas,
            showCalendarOnCanvas: showCalendarOnCanvas
        )
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        if let rawStyle = defaults.string(forKey: Keys.textStyle),
           let parsedStyle = CanvasTextStyle(rawValue: rawStyle) {
            self.textStyle = parsedStyle
        } else {
            self.textStyle = Defaults.textStyle
        }

        if defaults.object(forKey: Keys.showCanvasBackdrop) != nil {
            self.showCanvasBackdrop = defaults.bool(forKey: Keys.showCanvasBackdrop)
        } else {
            self.showCanvasBackdrop = Defaults.showCanvasBackdrop
        }

        self.selectedWallpaperID = defaults.string(forKey: Keys.selectedWallpaperID)

        if let rawSpace = defaults.string(forKey: Keys.desktopIconSpace),
           let parsedSpace = DesktopIconSpace(rawValue: rawSpace) {
            self.desktopIconSpace = parsedSpace
        } else {
            self.desktopIconSpace = Defaults.desktopIconSpace
        }

        if let storedName = defaults.string(forKey: Keys.userName) {
            self.userName = storedName
        } else {
            self.userName = Defaults.userName
        }

        if defaults.object(forKey: Keys.showRemindersOnCanvas) != nil {
            self.showRemindersOnCanvas = defaults.bool(forKey: Keys.showRemindersOnCanvas)
        } else {
            self.showRemindersOnCanvas = Defaults.showRemindersOnCanvas
        }

        if defaults.object(forKey: Keys.showCalendarOnCanvas) != nil {
            self.showCalendarOnCanvas = defaults.bool(forKey: Keys.showCalendarOnCanvas)
        } else {
            self.showCalendarOnCanvas = Defaults.showCalendarOnCanvas
        }

        if defaults.object(forKey: Keys.hasCompletedOnboarding) != nil {
            self.hasCompletedOnboarding = defaults.bool(forKey: Keys.hasCompletedOnboarding)
        } else {
            self.hasCompletedOnboarding = Defaults.hasCompletedOnboarding
        }

        if defaults.object(forKey: Keys.hasAppliedInitialWallpaper) != nil {
            self.hasAppliedInitialWallpaper = defaults.bool(forKey: Keys.hasAppliedInitialWallpaper)
        } else {
            self.hasAppliedInitialWallpaper = Defaults.hasAppliedInitialWallpaper
        }

        if defaults.object(forKey: Keys.hasConfiguredLaunchAtLogin) != nil {
            self.hasConfiguredLaunchAtLogin = defaults.bool(forKey: Keys.hasConfiguredLaunchAtLogin)
        } else {
            self.hasConfiguredLaunchAtLogin = false
        }
    }

    func resetCanvasDefaults() {
        textStyle = Defaults.textStyle
        showCanvasBackdrop = Defaults.showCanvasBackdrop
        desktopIconSpace = Defaults.desktopIconSpace
        showRemindersOnCanvas = Defaults.showRemindersOnCanvas
        showCalendarOnCanvas = Defaults.showCalendarOnCanvas
    }

    private func notifyCanvasSettingsChanged() {
        onCanvasSettingsChanged?(canvasPayload)
    }
}
