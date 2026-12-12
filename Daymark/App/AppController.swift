import AppKit
import ServiceManagement
import SwiftUI

@MainActor
final class AppController: NSObject, NSApplicationDelegate {
    private let settings: DaymarkSettings
    private let habitStore: HabitStore
    private let reminderStore: ReminderStore
    private let calendarStore: CalendarStore
    private let focusTimerStore: FocusTimerStore
    private let wallpaperManager: DesktopWallpaperManager
    private let canvasManager: HabitCanvasManager

    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private var settingsWindow: NSWindow?
    private var onboardingWindow: NSWindow?

    override init() {
        let settings = DaymarkSettings()
        let habitStore = HabitStore()
        let reminderStore = ReminderStore()
        let calendarStore = CalendarStore()
        let focusTimerStore = FocusTimerStore()
        let wallpaperManager = DesktopWallpaperManager()
        let canvasManager = HabitCanvasManager(
            settings: settings,
            habitStore: habitStore,
            reminderStore: reminderStore,
            calendarStore: calendarStore
        )

        self.settings = settings
        self.habitStore = habitStore
        self.reminderStore = reminderStore
        self.calendarStore = calendarStore
        self.focusTimerStore = focusTimerStore
        self.wallpaperManager = wallpaperManager
        self.canvasManager = canvasManager
        super.init()

        focusTimerStore.onFocusSessionCompleted = { [weak self] linkedHabitID in
            guard let self,
                  let linkedHabitID,
                  self.habitStore.activeHabits.contains(where: { $0.id == linkedHabitID }) else {
                return
            }
            self.habitStore.setCompleted(true, habitId: linkedHabitID)
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            return
        }

        NSApp.setActivationPolicy(.accessory)
        ensureDefaultLaunchAtLoginIfNeeded()
        applyInitialWallpaperIfNeeded()
        setupMenuBarAndPopover()
        observeFocusTimerForMenuBar()

        canvasManager.start()
        reminderStore.start()
        calendarStore.start()

        if Self.isRunningFromDiskImageOrTranslocated {
            presentApplicationsFolderReminder()
        } else if !settings.hasCompletedOnboarding {
            showOnboardingWindow()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            return
        }
        focusTimerStore.pause()
        calendarStore.stop()
        reminderStore.stop()
        canvasManager.stop()
    }

    private func setupMenuBarAndPopover() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = BrandAssets.menuBarTemplateImage()
            button.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            button.target = self
            button.action = #selector(togglePopoverAction(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        self.statusItem = item

        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        popover.contentSize = NSSize(width: 470, height: 580)
        let rootView = PopoverView(
            habitStore: habitStore,
            reminderStore: reminderStore,
            calendarStore: calendarStore,
            focusTimerStore: focusTimerStore,
            settings: settings,
            onOpenSettings: { [weak self] in
                self?.popover?.performClose(nil)
                self?.showSettingsWindow()
            },
            onQuit: {
                NSApp.terminate(nil)
            }
        )
        popover.contentViewController = NSHostingController(rootView: rootView)
        self.popover = popover
        updateStatusButtonDisplay()
    }

    private func observeFocusTimerForMenuBar() {
        withObservationTracking {
            _ = focusTimerStore.isRunning
            _ = focusTimerStore.remainingSeconds
            _ = focusTimerStore.phase
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.updateStatusButtonDisplay()
                self.observeFocusTimerForMenuBar()
            }
        }
    }

    private func updateStatusButtonDisplay() {
        guard let item = statusItem, let button = item.button else { return }
        if focusTimerStore.isRunning {
            item.length = NSStatusItem.variableLength
            button.imagePosition = .imageLeading
            button.title = " \(focusTimerStore.formattedRemaining)"
        } else {
            item.length = NSStatusItem.squareLength
            button.imagePosition = .imageOnly
            button.title = ""
        }
    }

    @objc private func togglePopoverAction(_ sender: AnyObject?) {
        guard let button = statusItem?.button, let popover else { return }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
            calendarStore.refreshIfStale()
            Task(priority: .utility) { @MainActor [weak self] in
                await self?.reminderStore.refreshIfStale()
            }
        }
    }

    private static var isRunningFromDiskImageOrTranslocated: Bool {
        let path = Bundle.main.bundlePath
        return path.hasPrefix("/Volumes/") || path.contains("/AppTranslocation/")
    }

    private func ensureDefaultLaunchAtLoginIfNeeded() {
        guard !Self.isRunningFromDiskImageOrTranslocated,
              DaymarkSettings.Defaults.launchAtLoginByDefault,
              !settings.hasConfiguredLaunchAtLogin else {
            return
        }
        settings.hasConfiguredLaunchAtLogin = true
        if SMAppService.mainApp.status != .enabled {
            try? SMAppService.mainApp.register()
        }
    }

    private func applyInitialWallpaperIfNeeded() {
        guard !settings.hasAppliedInitialWallpaper else {
            return
        }
        settings.hasAppliedInitialWallpaper = true
        if let preset = wallpaperManager.defaultInitialPreset() {
            wallpaperManager.applyPreset(preset, settings: settings)
        }
    }

    private func presentApplicationsFolderReminder() {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "Move Daymark to Applications"
        alert.informativeText = "Daymark was opened directly from a disk image or temporary folder. Drag Daymark into your Applications folder first so settings, permissions, and Launch at Login work properly."
        alert.addButton(withTitle: "Open Applications Folder")
        alert.addButton(withTitle: "Continue Anyway")

        NSApp.activate(ignoringOtherApps: true)
        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications", isDirectory: true))
            NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
            NSApp.terminate(nil)
            return
        }

        if !settings.hasCompletedOnboarding {
            showOnboardingWindow()
        }
    }

    private func showSettingsWindow() {
        if settingsWindow == nil {
            let rootView = SettingsView(
                settings: settings,
                habitStore: habitStore,
                reminderStore: reminderStore,
                calendarStore: calendarStore,
                focusTimerStore: focusTimerStore,
                wallpaperManager: wallpaperManager,
                onOpenOnboarding: { [weak self] in
                    self?.showOnboardingWindow()
                }
            )
            let hostingController = NSHostingController(rootView: rootView)
            let window = NSWindow(contentViewController: hostingController)
            window.title = "Daymark Settings"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.isReleasedWhenClosed = false
            window.minSize = NSSize(width: 720, height: 500)
            window.setContentSize(NSSize(width: 780, height: 560))
            window.center()
            self.settingsWindow = window
        }

        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    private func showOnboardingWindow() {
        if let onboardingWindow, onboardingWindow.isVisible {
            NSApp.activate(ignoringOtherApps: true)
            onboardingWindow.makeKeyAndOrderFront(nil)
            return
        }

        let rootView = OnboardingView(
            settings: settings,
            reminderStore: reminderStore,
            calendarStore: calendarStore,
            wallpaperManager: wallpaperManager,
            onOpenSettings: { [weak self] in
                self?.showSettingsWindow()
            },
            onComplete: { [weak self] in
                self?.onboardingWindow?.close()
            }
        )
        let hostingController = NSHostingController(rootView: rootView)
        let window = NSWindow(contentViewController: hostingController)
        window.title = "Daymark Setup"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.setContentSize(NSSize(width: 560, height: 530))
        window.center()
        self.onboardingWindow = window

        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}
