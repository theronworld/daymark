import AppKit
import EventKit
import Foundation
import Observation

private final class EventKitBridge: @unchecked Sendable {
    private let eventStore = EKEventStore()

    func authorizationStatus() -> EKAuthorizationStatus {
        EKEventStore.authorizationStatus(for: .reminder)
    }

    func requestAccess() async throws -> Bool {
        try await eventStore.requestFullAccessToReminders()
    }

    func fetchReminders(referenceDate: Date) async -> [ReminderItem] {
        let incompletePredicate = eventStore.predicateForIncompleteReminders(
            withDueDateStarting: nil,
            ending: nil,
            calendars: nil
        )

        let calendar = Calendar.current
        let startOfToday = calendar.startOfDay(for: referenceDate)
        let endOfToday = calendar.date(byAdding: .day, value: 1, to: startOfToday)
        let completedTodayPredicate = eventStore.predicateForCompletedReminders(
            withCompletionDateStarting: startOfToday,
            ending: endOfToday,
            calendars: nil
        )

        let incomplete = await fetchItems(matching: incompletePredicate, referenceDate: referenceDate)
        let completedToday = await fetchItems(matching: completedTodayPredicate, referenceDate: referenceDate)

        var seen = Set<String>()
        var deduplicated: [ReminderItem] = []
        deduplicated.reserveCapacity(incomplete.count + completedToday.count)
        for item in incomplete + completedToday where seen.insert(item.id).inserted {
            deduplicated.append(item)
        }
        return ReminderFormatting.sortReminders(deduplicated)
    }

    func setCompleted(id: String, toggleFrom currentState: Bool? = nil) throws -> Bool {
        guard let ekReminder = eventStore.calendarItem(withIdentifier: id) as? EKReminder else {
            return false
        }
        let nextCompleted = currentState.map { !$0 } ?? !ekReminder.isCompleted
        ekReminder.isCompleted = nextCompleted
        ekReminder.completionDate = nextCompleted ? Date() : nil
        try eventStore.save(ekReminder, commit: true)
        return nextCompleted
    }

    func addReminder(title: String, dueDate: Date?, hasTime: Bool) throws -> Bool {
        guard let targetCalendar = eventStore.defaultCalendarForNewReminders()
                ?? eventStore.calendars(for: .reminder).first(where: { $0.allowsContentModifications }) else {
            return false
        }

        let reminder = EKReminder(eventStore: eventStore)
        reminder.title = title
        reminder.calendar = targetCalendar
        if let dueDate {
            reminder.dueDateComponents = ReminderFormatting.dueDateComponents(for: dueDate, hasTime: hasTime)
        }
        try eventStore.save(reminder, commit: true)
        return true
    }

    func updateReminder(id: String, title: String, dueDate: Date?, hasTime: Bool) throws -> Bool {
        guard let ekReminder = eventStore.calendarItem(withIdentifier: id) as? EKReminder else {
            return false
        }
        ekReminder.title = title
        if let dueDate {
            ekReminder.dueDateComponents = ReminderFormatting.dueDateComponents(for: dueDate, hasTime: hasTime)
        } else {
            ekReminder.dueDateComponents = nil
            ekReminder.alarms?.forEach { ekReminder.removeAlarm($0) }
        }
        try eventStore.save(ekReminder, commit: true)
        return true
    }

    func deleteReminder(id: String) throws -> Bool {
        guard let ekReminder = eventStore.calendarItem(withIdentifier: id) as? EKReminder else {
            return false
        }
        try eventStore.remove(ekReminder, commit: true)
        return true
    }

    private func fetchItems(matching predicate: NSPredicate, referenceDate: Date) async -> [ReminderItem] {
        await withCheckedContinuation { continuation in
            eventStore.fetchReminders(matching: predicate) { ekReminders in
                let converted = Self.convertReminders(ekReminders ?? [], referenceDate: referenceDate)
                continuation.resume(returning: converted)
            }
        }
    }

    private static func convertReminders(
        _ ekReminders: [EKReminder],
        referenceDate: Date
    ) -> [ReminderItem] {
        let calendar = Calendar.current
        return ekReminders.compactMap { ek in
            let title = (ek.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { return nil }

            let hasTime = ek.dueDateComponents?.hour != nil
            let dueDate: Date? = ek.dueDateComponents.flatMap { calendar.date(from: $0) }

            let formatted = ReminderFormatting.makeDueLabel(
                dueDate: dueDate,
                hasTime: hasTime,
                isCompleted: ek.isCompleted,
                referenceDate: referenceDate,
                calendar: calendar
            )

            return ReminderItem(
                id: ek.calendarItemIdentifier,
                title: title,
                listTitle: ek.calendar?.title ?? "Reminders",
                listColorHex: nil,
                dueDate: dueDate,
                hasTime: hasTime,
                dueLabel: formatted.label,
                isOverdue: formatted.isOverdue,
                isDueToday: formatted.isDueToday,
                isCompleted: ek.isCompleted,
                priority: ek.priority
            )
        }
    }
}

@MainActor
@Observable
final class ReminderStore {
    private let bridge = EventKitBridge()
    private var storeObserver: NSObjectProtocol?
    private var refreshTask: Task<Void, Never>?
    private var lastRefreshDate: Date?

    private(set) var accessState: ReminderAccessState = .notDetermined
    private(set) var reminders: [ReminderItem] = []
    private(set) var errorMessage: String?

    var onRemindersChanged: (() -> Void)?

    var incompleteReminders: [ReminderItem] {
        reminders.filter { !$0.isCompleted }
    }

    var canvasReminders: [CanvasReminderPayload] {
        incompleteReminders.prefix(12).map { item in
            CanvasReminderPayload(
                id: item.id,
                title: item.title,
                listTitle: item.listTitle,
                dueLabel: item.dueLabel,
                isOverdue: item.isOverdue,
                isCompleted: item.isCompleted
            )
        }
    }

    var totalIncompleteCount: Int {
        incompleteReminders.count
    }

    init() {
        syncAuthorizationState()
    }

    func start() {
        syncAuthorizationState()
        registerObserver()

        Task { @MainActor [weak self] in
            guard let self else { return }
            if self.accessState == .notDetermined {
                await self.requestAccess()
            } else if self.accessState == .authorized {
                await self.refresh()
            }
        }
    }

    func stop() {
        refreshTask?.cancel()
        refreshTask = nil
        if let storeObserver {
            NotificationCenter.default.removeObserver(storeObserver)
            self.storeObserver = nil
        }
    }

    func requestAccess() async {
        errorMessage = nil
        do {
            let granted = try await bridge.requestAccess()
            syncAuthorizationState()
            if granted {
                await refresh()
            }
        } catch {
            syncAuthorizationState()
            errorMessage = error.localizedDescription
        }
    }

    func openSystemPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders") {
            NSWorkspace.shared.open(url)
        }
    }

    func refreshIfStale(maxAge: TimeInterval = 20) async {
        syncAuthorizationState()
        guard accessState == .authorized else {
            if !reminders.isEmpty {
                reminders = []
                onRemindersChanged?()
            }
            return
        }
        if let lastRefreshDate, Date().timeIntervalSince(lastRefreshDate) < maxAge {
            return
        }
        await refresh()
    }

    func refresh() async {
        syncAuthorizationState()
        guard accessState == .authorized else {
            if !reminders.isEmpty {
                reminders = []
                onRemindersChanged?()
            }
            return
        }

        let sorted = await bridge.fetchReminders(referenceDate: Date())
        lastRefreshDate = Date()
        if sorted != reminders {
            reminders = sorted
            onRemindersChanged?()
        }
    }

    @discardableResult
    func toggleReminder(id: String) -> Bool {
        guard accessState == .authorized else { return false }
        let currentIndex = reminders.firstIndex(where: { $0.id == id })
        let currentCompleted = currentIndex.map { reminders[$0].isCompleted }

        do {
            let nextCompleted = try bridge.setCompleted(id: id, toggleFrom: currentCompleted)
            if let idx = currentIndex {
                let current = reminders[idx]
                let updated = ReminderItem(
                    id: current.id,
                    title: current.title,
                    listTitle: current.listTitle,
                    listColorHex: current.listColorHex,
                    dueDate: current.dueDate,
                    hasTime: current.hasTime,
                    dueLabel: current.dueLabel,
                    isOverdue: nextCompleted ? false : current.isOverdue,
                    isDueToday: current.isDueToday,
                    isCompleted: nextCompleted,
                    priority: current.priority
                )
                reminders[idx] = updated
                reminders = ReminderFormatting.sortReminders(reminders)
                lastRefreshDate = Date()
                onRemindersChanged?()
            }
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    @discardableResult
    func addReminder(title: String, dueDate: Date?, hasTime: Bool) -> Bool {
        guard accessState == .authorized else { return false }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }

        do {
            let saved = try bridge.addReminder(title: trimmed, dueDate: dueDate, hasTime: hasTime)
            if !saved {
                errorMessage = "No writable Apple Reminders list found."
                return false
            }
            scheduleRefresh()
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    @discardableResult
    func updateReminder(id: String, title: String, dueDate: Date?, hasTime: Bool) -> Bool {
        guard accessState == .authorized else { return false }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }

        do {
            let saved = try bridge.updateReminder(id: id, title: trimmed, dueDate: dueDate, hasTime: hasTime)
            guard saved else {
                errorMessage = "Could not find reminder to update."
                return false
            }

            if let idx = reminders.firstIndex(where: { $0.id == id }) {
                let current = reminders[idx]
                let formatted = ReminderFormatting.makeDueLabel(
                    dueDate: dueDate,
                    hasTime: dueDate != nil && hasTime,
                    isCompleted: current.isCompleted
                )
                reminders[idx] = ReminderItem(
                    id: current.id,
                    title: trimmed,
                    listTitle: current.listTitle,
                    listColorHex: current.listColorHex,
                    dueDate: dueDate,
                    hasTime: dueDate != nil && hasTime,
                    dueLabel: formatted.label,
                    isOverdue: formatted.isOverdue,
                    isDueToday: formatted.isDueToday,
                    isCompleted: current.isCompleted,
                    priority: current.priority
                )
                reminders = ReminderFormatting.sortReminders(reminders)
                lastRefreshDate = Date()
                onRemindersChanged?()
            }
            scheduleRefresh()
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    @discardableResult
    func deleteReminder(id: String) -> Bool {
        guard accessState == .authorized else { return false }
        do {
            let deleted = try bridge.deleteReminder(id: id)
            guard deleted else { return false }
            reminders.removeAll { $0.id == id }
            lastRefreshDate = Date()
            onRemindersChanged?()
            scheduleRefresh()
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    private func syncAuthorizationState() {
        switch bridge.authorizationStatus() {
        case .fullAccess:
            accessState = .authorized
        case .notDetermined:
            accessState = .notDetermined
        case .restricted:
            accessState = .restricted
        case .denied, .writeOnly:
            accessState = .denied
        @unknown default:
            accessState = .denied
        }
    }

    private func registerObserver() {
        guard storeObserver == nil else { return }
        storeObserver = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.scheduleRefresh()
            }
        }
    }

    private func scheduleRefresh() {
        refreshTask?.cancel()
        refreshTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled, let self else { return }
            await self.refresh()
        }
    }
}
