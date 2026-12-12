import AppKit
import EventKit
import Foundation
import Observation
import os

private let calendarLog = Logger(subsystem: "world.theron.daymark", category: "Calendar")

private final class CalendarEventKitBridge: @unchecked Sendable {
    private var eventStore = EKEventStore()

    func authorizationStatus() -> EKAuthorizationStatus {
        EKEventStore.authorizationStatus(for: .event)
    }

    func resetStore() {
        eventStore = EKEventStore()
    }

    func requestAccess() async throws -> Bool {
        try await eventStore.requestFullAccessToEvents()
    }

    func fetchUpcomingEvents(referenceDate: Date = Date()) -> [CalendarEventItem] {
        let calendarsCount = eventStore.calendars(for: .event).count
        calendarLog.notice("Calendar fetchUpcomingEvents calendarsCount=\(calendarsCount, privacy: .public)")
        let calendar = Calendar.current
        let startOfToday = calendar.startOfDay(for: referenceDate)
        guard let endOfTomorrow = calendar.date(byAdding: .day, value: 2, to: startOfToday) else {
            return []
        }

        let predicate = eventStore.predicateForEvents(
            withStart: startOfToday,
            end: endOfTomorrow,
            calendars: nil
        )

        let ekEvents = eventStore.events(matching: predicate)
        var seenIDs = Set<String>()
        var converted: [CalendarEventItem] = []
        converted.reserveCapacity(ekEvents.count)

        for ek in ekEvents {
            guard ek.status != .canceled else { continue }
            guard let start = ek.startDate, let end = ek.endDate else { continue }
            // Skip timed events that already ended; keep active & upcoming events plus today's all-day events
            if ek.isAllDay {
                if end <= startOfToday { continue }
            } else if end <= referenceDate {
                continue
            }

            let rawTitle = (ek.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !rawTitle.isEmpty else { continue }

            let key = "\(ek.calendarItemIdentifier):\(Int(start.timeIntervalSince1970))"
            guard seenIDs.insert(key).inserted else { continue }

            let labels = CalendarFormatting.makeLabels(
                startDate: start,
                endDate: end,
                isAllDay: ek.isAllDay,
                referenceDate: referenceDate,
                calendar: calendar
            )

            let location = (ek.location ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

            converted.append(
                CalendarEventItem(
                    id: key,
                    title: rawTitle,
                    calendarTitle: ek.calendar?.title ?? "Calendar",
                    calendarColorHex: nil,
                    startDate: start,
                    endDate: end,
                    isAllDay: ek.isAllDay,
                    location: location.isEmpty ? nil : location,
                    timeLabel: labels.timeLabel,
                    relativeLabel: labels.relativeLabel,
                    isHappeningNow: labels.isHappeningNow
                )
            )
        }

        return CalendarFormatting.sortEvents(converted)
    }
}

@MainActor
@Observable
final class CalendarStore {
    private let bridge = CalendarEventKitBridge()
    private var storeObserver: NSObjectProtocol?
    private var refreshTask: Task<Void, Never>?
    private var periodicTimer: Timer?
    private var lastRefreshDate: Date?
    private var hasGrantedAccessInSession = false

    private(set) var accessState: CalendarAccessState = .notDetermined
    private(set) var events: [CalendarEventItem] = []
    private(set) var errorMessage: String?

    var onEventsChanged: (() -> Void)?

    var canvasEvents: [CanvasCalendarEventPayload] {
        Array(events.prefix(6)).map { item in
            CanvasCalendarEventPayload(
                id: item.id,
                title: item.title,
                calendarTitle: item.calendarTitle,
                timeLabel: item.timeLabel,
                relativeLabel: item.relativeLabel,
                isAllDay: item.isAllDay,
                isHappeningNow: item.isHappeningNow
            )
        }
    }

    init() {
        syncAuthorizationState()
    }

    func start() {
        syncAuthorizationState()
        registerObserver()
        startPeriodicTimer()

        Task { @MainActor [weak self] in
            guard let self else { return }
            if self.accessState == .notDetermined {
                await self.requestAccess()
            } else if self.accessState == .authorized {
                self.refresh()
            }
        }
    }

    func stop() {
        refreshTask?.cancel()
        refreshTask = nil
        periodicTimer?.invalidate()
        periodicTimer = nil
        if let storeObserver {
            NotificationCenter.default.removeObserver(storeObserver)
            self.storeObserver = nil
        }
    }

    func requestAccess() async {
        errorMessage = nil
        do {
            let granted = try await bridge.requestAccess()
            let rawStatus = bridge.authorizationStatus().rawValue
            calendarLog.notice("Calendar requestAccess finished: granted=\(granted, privacy: .public), statusRaw=\(rawStatus, privacy: .public)")
            if granted {
                hasGrantedAccessInSession = true
                bridge.resetStore()
                accessState = .authorized
                refresh()
            } else {
                hasGrantedAccessInSession = false
                syncAuthorizationState()
            }
        } catch {
            hasGrantedAccessInSession = false
            syncAuthorizationState()
            errorMessage = error.localizedDescription
            calendarLog.error("Calendar requestAccess failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func openSystemPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
            NSWorkspace.shared.open(url)
        }
    }

    func refreshIfStale(maxAge: TimeInterval = 30) {
        syncAuthorizationState()
        guard accessState == .authorized else {
            if !events.isEmpty {
                events = []
                onEventsChanged?()
            }
            return
        }
        if let lastRefreshDate, Date().timeIntervalSince(lastRefreshDate) < maxAge {
            return
        }
        refresh()
    }

    func refresh() {
        syncAuthorizationState()
        guard accessState == .authorized else {
            if !events.isEmpty {
                events = []
                onEventsChanged?()
            }
            return
        }

        let sorted = bridge.fetchUpcomingEvents(referenceDate: Date())
        calendarLog.notice("Calendar refresh fetched \(sorted.count, privacy: .public) upcoming events")
        lastRefreshDate = Date()
        if sorted != events {
            events = sorted
            onEventsChanged?()
        }
    }

    private func syncAuthorizationState() {
        let status = bridge.authorizationStatus()
        calendarLog.debug("Calendar authorizationStatus rawValue=\(status.rawValue, privacy: .public)")
        switch status {
        case .fullAccess:
            accessState = .authorized
        case .notDetermined:
            accessState = hasGrantedAccessInSession ? .authorized : .notDetermined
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

    private func startPeriodicTimer() {
        guard periodicTimer == nil else { return }
        let timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refresh()
            }
        }
        timer.tolerance = 10
        periodicTimer = timer
    }

    private func scheduleRefresh() {
        refreshTask?.cancel()
        refreshTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled, let self else { return }
            self.refresh()
        }
    }
}
