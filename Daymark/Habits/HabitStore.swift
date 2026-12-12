import Foundation
import Observation

@MainActor
@Observable
final class HabitStore {
    private struct StoreDocument: Codable {
        var habits: [Habit]
        var logs: [HabitLog]
    }

    private static let filename = "habits.json"

    let storageDirectory: URL
    private(set) var habits: [Habit] = []
    private(set) var logs: [HabitLog] = []

    var onStoreChanged: (() -> Void)?
    var onHabitCompleted: ((UUID, String) -> Void)?

    private var storeFileURL: URL {
        storageDirectory.appendingPathComponent(Self.filename)
    }

    private static let canvasMonthFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "MMMM"
        return formatter
    }()

    @ObservationIgnored
    private var completedDatesByHabit: [UUID: Set<String>] = [:]
    @ObservationIgnored
    private var cachedTodayDateKey: String = ""
    private(set) var cachedActiveHabits: [Habit] = []
    private(set) var todayStatsCache: [UUID: HabitStats] = [:]

    private(set) var cachedCompletedCountToday: Int = 0

    var activeHabits: [Habit] {
        cachedActiveHabits
    }

    var archivedHabits: [Habit] {
        habits
            .filter { $0.archived }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    init(storageDirectory: URL? = nil, seedDefaultsIfMissing: Bool = true, referenceDate: Date = Date()) {
        if let storageDirectory {
            self.storageDirectory = storageDirectory
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            self.storageDirectory = appSupport.appendingPathComponent("Daymark", isDirectory: true)
        }

        load(seedDefaultsIfMissing: seedDefaultsIfMissing, referenceDate: referenceDate)
    }

    // MARK: - Persistence

    func load(seedDefaultsIfMissing: Bool = true, referenceDate: Date = Date()) {
        if FileManager.default.fileExists(atPath: storeFileURL.path),
           let data = try? Data(contentsOf: storeFileURL) {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            if let decoded = try? decoder.decode(StoreDocument.self, from: data) {
                self.habits = decoded.habits
                self.logs = decoded.logs
                rebuildCaches(referenceDate: referenceDate)
                return
            }
        }

        if seedDefaultsIfMissing {
            seedSampleHabits(referenceDate: referenceDate)
            rebuildCaches(referenceDate: referenceDate)
            persist()
        } else {
            self.habits = []
            self.logs = []
            rebuildCaches(referenceDate: referenceDate)
        }
    }

    private func rebuildCaches(referenceDate: Date = Date(), calendar: Calendar = .current) {
        var dateMap: [UUID: Set<String>] = [:]
        dateMap.reserveCapacity(habits.count)
        for log in logs where log.completed {
            dateMap[log.habitId, default: []].insert(log.date)
        }
        completedDatesByHabit = dateMap

        let active = habits
            .filter { !$0.archived }
            .sorted {
                if $0.sortOrder != $1.sortOrder {
                    return $0.sortOrder < $1.sortOrder
                }
                return $0.createdAt < $1.createdAt
            }
        cachedActiveHabits = active

        let todayKey = HabitDateCodec.dateString(from: referenceDate, calendar: calendar)
        cachedTodayDateKey = todayKey

        var statsMap: [UUID: HabitStats] = [:]
        statsMap.reserveCapacity(active.count)
        var doneToday = 0
        for habit in active {
            let completedSet = dateMap[habit.id] ?? []
            if completedSet.contains(todayKey) {
                doneToday += 1
            }
            statsMap[habit.id] = computeStats(
                completedSet: completedSet,
                referenceDate: referenceDate,
                calendar: calendar
            )
        }
        todayStatsCache = statsMap
        cachedCompletedCountToday = doneToday
    }

    private func persist() {
        do {
            if !FileManager.default.fileExists(atPath: storageDirectory.path) {
                try FileManager.default.createDirectory(at: storageDirectory, withIntermediateDirectories: true)
            }
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(StoreDocument(habits: habits, logs: logs))
            try data.write(to: storeFileURL, options: .atomic)
        } catch {
            // Keep running cleanly in memory if disk is temporarily read-only.
        }
    }

    // MARK: - Mutations

    @discardableResult
    func addHabit(
        name: String,
        category: String = "Daily",
        targetDaysPerWeek: Int = 7,
        accentColor: HabitAccentColor = .gold
    ) -> Habit {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let nextOrder = (habits.map(\.sortOrder).max() ?? -1) + 1
        let habit = Habit(
            name: trimmed.isEmpty ? "New Habit" : trimmed,
            category: category.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Daily" : category,
            targetDaysPerWeek: targetDaysPerWeek,
            accentColor: accentColor,
            sortOrder: nextOrder
        )
        habits.append(habit)
        rebuildCaches()
        persist()
        onStoreChanged?()
        return habit
    }

    func updateHabit(_ updated: Habit) {
        guard let idx = habits.firstIndex(where: { $0.id == updated.id }) else { return }
        habits[idx] = updated
        rebuildCaches()
        persist()
        onStoreChanged?()
    }

    func moveActiveHabits(fromOffsets source: IndexSet, toOffset destination: Int) {
        var ordered = activeHabits
        let itemsToMove = source.map { ordered[$0] }
        for index in source.sorted(by: >) {
            ordered.remove(at: index)
        }
        let adjustedDest = destination - source.filter { $0 < destination }.count
        ordered.insert(contentsOf: itemsToMove, at: min(max(0, adjustedDest), ordered.count))

        for (orderIndex, habit) in ordered.enumerated() {
            if let idx = habits.firstIndex(where: { $0.id == habit.id }) {
                habits[idx].sortOrder = orderIndex
            }
        }
        rebuildCaches()
        persist()
        onStoreChanged?()
    }

    func setArchived(_ archived: Bool, habitId: UUID) {
        guard let idx = habits.firstIndex(where: { $0.id == habitId }) else { return }
        habits[idx].archived = archived
        rebuildCaches()
        persist()
        onStoreChanged?()
    }

    func deleteHabit(id: UUID) {
        habits.removeAll { $0.id == id }
        logs.removeAll { $0.habitId == id }
        rebuildCaches()
        persist()
        onStoreChanged?()
    }

    @discardableResult
    func toggleHabit(id: UUID, on date: Date = Date(), note: String? = nil) -> Bool {
        let dateStr = HabitDateCodec.dateString(from: date)
        let currentlyDone = isCompleted(habitId: id, dateString: dateStr)
        let nextDone = !currentlyDone
        setCompleted(nextDone, habitId: id, dateString: dateStr, note: note)
        return nextDone
    }

    func setCompleted(
        _ completed: Bool,
        habitId: UUID,
        date: Date = Date(),
        note: String? = nil
    ) {
        let dateStr = HabitDateCodec.dateString(from: date)
        setCompleted(completed, habitId: habitId, dateString: dateStr, note: note)
    }

    func setCompleted(
        _ completed: Bool,
        habitId: UUID,
        dateString: String,
        note: String? = nil
    ) {
        if let idx = logs.firstIndex(where: { $0.habitId == habitId && $0.date == dateString }) {
            logs[idx].completed = completed
            if let note {
                logs[idx].note = note
            }
            logs[idx].loggedAt = Date()
        } else {
            logs.append(
                HabitLog(
                    date: dateString,
                    habitId: habitId,
                    completed: completed,
                    note: note,
                    loggedAt: Date()
                )
            )
        }

        rebuildCaches()
        persist()
        onStoreChanged?()
        if completed {
            onHabitCompleted?(habitId, dateString)
        }
    }

    // MARK: - Queries & Stats

    func isCompleted(habitId: UUID, on date: Date = Date()) -> Bool {
        isCompleted(habitId: habitId, dateString: HabitDateCodec.dateString(from: date))
    }

    func isCompleted(habitId: UUID, dateString: String) -> Bool {
        completedDatesByHabit[habitId]?.contains(dateString) ?? false
    }

    func completedCountToday(referenceDate: Date = Date()) -> Int {
        let today = HabitDateCodec.dateString(from: referenceDate)
        if today == cachedTodayDateKey {
            return cachedCompletedCountToday
        }
        return activeHabits.filter { isCompleted(habitId: $0.id, dateString: today) }.count
    }

    func todayStats(for habitId: UUID) -> HabitStats {
        let todayKey = HabitDateCodec.dateString(from: Date())
        if todayKey == cachedTodayDateKey, let cached = todayStatsCache[habitId] {
            return cached
        }
        return stats(for: habitId)
    }

    func stats(for habitId: UUID, referenceDate: Date = Date(), calendar: Calendar = .current) -> HabitStats {
        let completedSet = completedDatesByHabit[habitId] ?? []
        return computeStats(completedSet: completedSet, referenceDate: referenceDate, calendar: calendar)
    }

    private func computeStats(
        completedSet: Set<String>,
        referenceDate: Date,
        calendar: Calendar
    ) -> HabitStats {
        let todayStr = HabitDateCodec.dateString(from: referenceDate, calendar: calendar)
        let completedToday = completedSet.contains(todayStr)

        // Current streak counts consecutive completed days up to today (or yesterday if today isn't logged yet).
        var currentStreak = 0
        var cursorDate: Date? = completedToday
            ? referenceDate
            : calendar.date(byAdding: .day, value: -1, to: referenceDate)

        while let checkDate = cursorDate {
            let key = HabitDateCodec.dateString(from: checkDate, calendar: calendar)
            if completedSet.contains(key) {
                currentStreak += 1
                cursorDate = calendar.date(byAdding: .day, value: -1, to: checkDate)
            } else {
                break
            }
        }

        // Longest streak across all logged dates
        let sortedDates = completedSet
            .compactMap { HabitDateCodec.date(from: $0, calendar: calendar) }
            .sorted()

        var longestStreak = 0
        var run = 0
        var previousDay: Date?
        for day in sortedDates {
            if let prev = previousDay,
               let expectedNext = calendar.date(byAdding: .day, value: 1, to: prev),
               calendar.isDate(expectedNext, inSameDayAs: day) {
                run += 1
            } else {
                run = 1
            }
            longestStreak = max(longestStreak, run)
            previousDay = day
        }

        // 30-day completion rate
        var completedInLast30 = 0
        for offset in 0..<30 {
            if let day = calendar.date(byAdding: .day, value: -offset, to: referenceDate) {
                let key = HabitDateCodec.dateString(from: day, calendar: calendar)
                if completedSet.contains(key) {
                    completedInLast30 += 1
                }
            }
        }
        let rate = Double(completedInLast30) / 30.0

        return HabitStats(
            currentStreak: currentStreak,
            longestStreak: longestStreak,
            completionRate30Days: rate,
            completedToday: completedToday
        )
    }

    func makeSevenDaySummaryText(referenceDate: Date = Date(), calendar: Calendar = .current) -> String {
        let active = activeHabits
        guard !active.isEmpty else {
            return "No active habits configured yet."
        }

        let todayStr = HabitDateCodec.dateString(from: referenceDate, calendar: calendar)
        let todayLines = active.map { habit in
            let done = isCompleted(habitId: habit.id, dateString: todayStr)
            let s = stats(for: habit.id, referenceDate: referenceDate, calendar: calendar)
            return "- \(habit.name) [\(habit.category)]: \(done ? "DONE today" : "not done today"), current streak \(s.currentStreak)d, best \(s.longestStreak)d, 30d rate \(Int((s.completionRate30Days * 100).rounded()))%"
        }

        var daySummaries: [String] = []
        for offset in (0..<7).reversed() {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: referenceDate) else { continue }
            let key = HabitDateCodec.dateString(from: day, calendar: calendar)
            let completedNames = active.filter { isCompleted(habitId: $0.id, dateString: key) }.map(\.name)
            let label = completedNames.isEmpty ? "none" : completedNames.joined(separator: ", ")
            daySummaries.append("\(key): \(completedNames.count)/\(active.count) (\(label))")
        }

        return """
        Today (\(todayStr)):
        \(todayLines.joined(separator: "\n"))

        Last 7 days:
        \(daySummaries.joined(separator: "\n"))
        """
    }

    func makeCanvasSnapshot(
        referenceDate: Date = Date(),
        calendar: Calendar = .current,
        reminders: [CanvasReminderPayload] = [],
        totalReminderCount: Int = 0,
        calendarEvents: [CanvasCalendarEventPayload] = [],
        totalUpcomingEventCount: Int = 0
    ) -> CanvasSnapshotPayload {
        let todayStr = HabitDateCodec.dateString(from: referenceDate, calendar: calendar)
        let active = activeHabits

        // Monthly dashboard payload for the current calendar month
        let monthComps = calendar.dateComponents([.year, .month, .day], from: referenceDate)
        let year = monthComps.year ?? 2026
        let month = monthComps.month ?? 1
        let todayDay = monthComps.day ?? 1

        let monthStartComps = DateComponents(year: year, month: month, day: 1, hour: 12)
        let monthStartDate = calendar.date(from: monthStartComps) ?? referenceDate
        let daysInMonth = calendar.range(of: .day, in: .month, for: monthStartDate)?.count ?? 30

        let monthName = Self.canvasMonthFormatter.string(from: monthStartDate)

        let weekdaySymbols = ["S", "M", "T", "W", "T", "F", "S"]
        var weekdayLetters: [String] = []
        var monthDateStrings: [String] = []
        weekdayLetters.reserveCapacity(daysInMonth)
        monthDateStrings.reserveCapacity(daysInMonth)

        for dayNum in 1...daysInMonth {
            if let d = calendar.date(byAdding: .day, value: dayNum - 1, to: monthStartDate) {
                let wd = (calendar.component(.weekday, from: d) - 1 + 7) % 7
                weekdayLetters.append(weekdaySymbols[wd])
                monthDateStrings.append(HabitDateCodec.dateString(from: d, calendar: calendar))
            }
        }

        let monthHabitRows: [CanvasMonthHabitPayload] = active.map { habit in
            let s = stats(for: habit.id, referenceDate: referenceDate, calendar: calendar)
            let daysFlags = monthDateStrings.map { isCompleted(habitId: habit.id, dateString: $0) }
            let completedCount = daysFlags.filter { $0 }.count
            let monthGoal = min(
                daysInMonth,
                max(1, Int((Double(habit.targetDaysPerWeek) * Double(daysInMonth) / 7.0).rounded()))
            )
            return CanvasMonthHabitPayload(
                id: habit.id.uuidString,
                name: habit.name,
                category: habit.category,
                accentHex: habit.accentColor.hexString,
                monthGoal: monthGoal,
                completedCount: completedCount,
                currentStreak: s.currentStreak,
                days: daysFlags
            )
        }

        let activeCount = active.count
        var dailyPercentages: [Double] = []
        dailyPercentages.reserveCapacity(daysInMonth)
        for dayIndex in 0..<daysInMonth {
            if dayIndex + 1 > todayDay || activeCount == 0 {
                dailyPercentages.append(0.0)
            } else {
                let doneCount = monthHabitRows.reduce(0) { partial, row in
                    partial + (row.days[dayIndex] ? 1 : 0)
                }
                dailyPercentages.append(Double(doneCount) / Double(activeCount))
            }
        }

        let overallCompleted = monthHabitRows.reduce(0) { $0 + $1.completedCount }
        let overallGoal = max(1, monthHabitRows.reduce(0) { $0 + $1.monthGoal })
        let overallPercent = monthHabitRows.isEmpty
            ? 0
            : min(100, Int(((Double(overallCompleted) / Double(overallGoal)) * 100.0).rounded()))
        let todayCompleted = completedCountToday(referenceDate: referenceDate)

        let monthDashboard = CanvasMonthDashboardPayload(
            monthName: monthName,
            year: year,
            daysInMonth: daysInMonth,
            todayDay: todayDay,
            weekdayLetters: weekdayLetters,
            dateStrings: monthDateStrings,
            dailyPercentages: dailyPercentages,
            overallCompletedCount: overallCompleted,
            overallGoalCount: monthHabitRows.isEmpty ? 0 : overallGoal,
            overallPercent: overallPercent,
            todayCompletedCount: todayCompleted,
            habits: monthHabitRows
        )

        return CanvasSnapshotPayload(
            todayDate: todayStr,
            monthDashboard: monthDashboard,
            reminders: reminders,
            totalReminderCount: max(reminders.count, totalReminderCount),
            calendarEvents: calendarEvents,
            totalUpcomingEventCount: max(calendarEvents.count, totalUpcomingEventCount)
        )
    }

    // MARK: - First-Launch Seeding

    private func seedSampleHabits(referenceDate: Date) {
        let cal = Calendar.current
        let gym = Habit(name: "Gym", category: "Health", targetDaysPerWeek: 5, accentColor: .gold, sortOrder: 0)
        let reading = Habit(name: "Reading", category: "Learning", targetDaysPerWeek: 7, accentColor: .amber, sortOrder: 1)
        let meditation = Habit(name: "Meditation", category: "Mindfulness", targetDaysPerWeek: 7, accentColor: .sky, sortOrder: 2)
        self.habits = [gym, reading, meditation]

        var seededLogs: [HabitLog] = []
        let gymOffsets = [1, 2, 4, 5, 7, 9, 11]
        let readingOffsets = [1, 2, 3, 4, 5, 6, 8, 10]
        let meditationOffsets = [1, 2, 3, 6, 7, 9]

        for offset in gymOffsets {
            if let d = cal.date(byAdding: .day, value: -offset, to: referenceDate) {
                seededLogs.append(HabitLog(date: HabitDateCodec.dateString(from: d, calendar: cal), habitId: gym.id, completed: true))
            }
        }
        for offset in readingOffsets {
            if let d = cal.date(byAdding: .day, value: -offset, to: referenceDate) {
                seededLogs.append(HabitLog(date: HabitDateCodec.dateString(from: d, calendar: cal), habitId: reading.id, completed: true))
            }
        }
        for offset in meditationOffsets {
            if let d = cal.date(byAdding: .day, value: -offset, to: referenceDate) {
                seededLogs.append(HabitLog(date: HabitDateCodec.dateString(from: d, calendar: cal), habitId: meditation.id, completed: true))
            }
        }

        self.logs = seededLogs
    }
}
