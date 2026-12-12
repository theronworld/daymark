import AppKit
import CoreGraphics
import Foundation

@MainActor
final class HabitCanvasManager {
    private struct DisplayEntry {
        let window: HabitCanvasWindow
        var screenFrame: NSRect
        var visibleFrame: NSRect
    }

    private let settings: DaymarkSettings
    private let habitStore: HabitStore
    private let reminderStore: ReminderStore
    private let calendarStore: CalendarStore
    private let powerMonitor: PowerMonitor
    private let desktopMonitor: DesktopDirectoryMonitor

    private var entries: [CGDirectDisplayID: DisplayEntry] = [:]
    private var screenObserver: NSObjectProtocol?
    private var clockChangeObserver: NSObjectProtocol?
    private var wakeObserver: NSObjectProtocol?
    private var dateRolloverTimer: Timer?
    private var lastTodayDateString: String = ""

    init(
        settings: DaymarkSettings,
        habitStore: HabitStore,
        reminderStore: ReminderStore,
        calendarStore: CalendarStore,
        powerMonitor: PowerMonitor = PowerMonitor(),
        desktopMonitor: DesktopDirectoryMonitor = DesktopDirectoryMonitor()
    ) {
        self.settings = settings
        self.habitStore = habitStore
        self.reminderStore = reminderStore
        self.calendarStore = calendarStore
        self.powerMonitor = powerMonitor
        self.desktopMonitor = desktopMonitor
    }

    static func displayID(for screen: NSScreen) -> CGDirectDisplayID? {
        guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return nil
        }
        return CGDirectDisplayID(number.uint32Value)
    }

    func start() {
        desktopMonitor.start { [weak self] _ in
            self?.pushSnapshotToAllDisplays()
        }

        reconcileDisplays()
        pushSnapshotToAllDisplays()
        lastTodayDateString = HabitDateCodec.dateString(from: Date())

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleScreenParametersChanged()
            }
        }

        clockChangeObserver = NotificationCenter.default.addObserver(
            forName: NSNotification.Name.NSSystemClockDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshDateRolloverIfNeeded()
            }
        }

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshDateRolloverIfNeeded()
            }
        }

        let timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshDateRolloverIfNeeded()
            }
        }
        timer.tolerance = 10
        dateRolloverTimer = timer

        powerMonitor.start(
            activeDisplaysProvider: { [weak self] in
                guard let self else { return [] }
                return self.entries.map { ($0.key, $0.value.visibleFrame) }
            },
            onChange: { [weak self] states in
                self?.applyPowerStates(states)
            }
        )

        settings.onCanvasSettingsChanged = { [weak self] payload in
            self?.applySettings(payload)
        }

        habitStore.onStoreChanged = { [weak self] in
            self?.pushSnapshotToAllDisplays()
        }
        habitStore.onHabitCompleted = { [weak self] habitID, dateString in
            self?.triggerCompletionBurst(habitID: habitID, dateString: dateString)
        }
        reminderStore.onRemindersChanged = { [weak self] in
            self?.pushSnapshotToAllDisplays()
        }
        calendarStore.onEventsChanged = { [weak self] in
            self?.pushSnapshotToAllDisplays()
        }
    }

    func stop() {
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
            self.screenObserver = nil
        }
        if let clockChangeObserver {
            NotificationCenter.default.removeObserver(clockChangeObserver)
            self.clockChangeObserver = nil
        }
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
        dateRolloverTimer?.invalidate()
        dateRolloverTimer = nil

        desktopMonitor.stop()
        powerMonitor.stop()

        for entry in entries.values {
            entry.window.teardown()
        }
        entries.removeAll()
    }

    func pushSnapshotToAllDisplays() {
        let snapshot = makeCurrentSnapshot()
        let itemCount = desktopMonitor.currentItemCount
        let mainDisplayID = CGMainDisplayID()

        for (id, entry) in entries {
            let reserve = DesktopSafeZone.rightReservePoints(
                mode: settings.desktopIconSpace,
                desktopItemCount: itemCount,
                visibleHeight: Double(entry.visibleFrame.height),
                isPrimaryDisplay: id == mainDisplayID
            )
            let insets = SafeInsetsPayload.from(
                screenFrame: entry.screenFrame,
                visibleFrame: entry.visibleFrame,
                desktopRightReserve: reserve
            )
            entry.window.updateSnapshot(snapshot, insets: insets)
        }
    }

    func triggerCompletionBurst(habitID: UUID, dateString: String) {
        for entry in entries.values {
            entry.window.triggerCompletionBurst(habitID: habitID, dateString: dateString)
        }
    }

    private func handleScreenParametersChanged() {
        _ = desktopMonitor.refreshNow()
        reconcileDisplays()
        pushSnapshotToAllDisplays()
        powerMonitor.refreshOcclusionAndNotify(force: true)
    }

    private func reconcileDisplays() {
        var activeByID: [CGDirectDisplayID: NSScreen] = [:]
        for screen in NSScreen.screens {
            if let id = Self.displayID(for: screen) {
                activeByID[id] = screen
            }
        }

        let removedIDs = entries.keys.filter { activeByID[$0] == nil }
        for id in removedIDs {
            if let removed = entries.removeValue(forKey: id) {
                removed.window.teardown()
            }
        }

        let currentSettings = settings.canvasPayload
        let snapshot = makeCurrentSnapshot()
        let itemCount = desktopMonitor.currentItemCount
        let mainDisplayID = CGMainDisplayID()

        for (id, screen) in activeByID {
            let reserve = DesktopSafeZone.rightReservePoints(
                mode: currentSettings.desktopIconSpace,
                desktopItemCount: itemCount,
                visibleHeight: Double(screen.visibleFrame.height),
                isPrimaryDisplay: id == mainDisplayID
            )
            let insets = SafeInsetsPayload.from(
                screenFrame: screen.frame,
                visibleFrame: screen.visibleFrame,
                desktopRightReserve: reserve
            )

            if var existing = entries[id] {
                if existing.screenFrame != screen.frame {
                    existing.window.setFrame(screen.frame, display: true)
                }
                existing.screenFrame = screen.frame
                existing.visibleFrame = screen.visibleFrame
                entries[id] = existing
                existing.window.updateSnapshot(snapshot, insets: insets)
            } else {
                let window = HabitCanvasWindow(screenFrame: screen.frame)
                window.updateSettings(currentSettings)
                window.updatePowerState(powerMonitor.powerState(for: id))
                window.updateSnapshot(snapshot, insets: insets)
                window.loadRenderer()
                window.orderFrontRegardless()

                entries[id] = DisplayEntry(
                    window: window,
                    screenFrame: screen.frame,
                    visibleFrame: screen.visibleFrame
                )
            }
        }
    }

    private func refreshDateRolloverIfNeeded() {
        let todayString = HabitDateCodec.dateString(from: Date())
        guard todayString != lastTodayDateString else { return }
        lastTodayDateString = todayString

        calendarStore.refreshIfStale(maxAge: 0)
        Task { @MainActor [weak self] in
            await self?.reminderStore.refreshIfStale(maxAge: 0)
        }
        pushSnapshotToAllDisplays()
    }

    private func applySettings(_ payload: CanvasSettingsPayload) {
        for entry in entries.values {
            entry.window.updateSettings(payload)
        }
        pushSnapshotToAllDisplays()
    }

    private func applyPowerStates(_ states: [CGDirectDisplayID: DisplayPowerState]) {
        for (id, state) in states {
            entries[id]?.window.updatePowerState(state)
        }
    }

    private func makeCurrentSnapshot() -> CanvasSnapshotPayload {
        let reminders = settings.showRemindersOnCanvas ? reminderStore.canvasReminders : []
        let totalReminders = settings.showRemindersOnCanvas ? reminderStore.totalIncompleteCount : 0
        let events = settings.showCalendarOnCanvas ? calendarStore.canvasEvents : []
        let totalEvents = settings.showCalendarOnCanvas ? calendarStore.events.count : 0

        return habitStore.makeCanvasSnapshot(
            reminders: reminders,
            totalReminderCount: totalReminders,
            calendarEvents: events,
            totalUpcomingEventCount: totalEvents
        )
    }
}
