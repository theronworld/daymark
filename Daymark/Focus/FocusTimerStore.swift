import AppKit
import Foundation
import Observation
import UserNotifications

enum FocusPhase: String, CaseIterable, Identifiable, Codable, Sendable {
    case focus
    case shortBreak
    case longBreak

    var id: String { rawValue }

    var title: String {
        switch self {
        case .focus: return "Focus"
        case .shortBreak: return "Short Break"
        case .longBreak: return "Long Break"
        }
    }

    var defaultMinutes: Int {
        switch self {
        case .focus: return 25
        case .shortBreak: return 5
        case .longBreak: return 15
        }
    }
}

@MainActor
@Observable
final class FocusTimerStore {
    static let focusDurationPresets = [15, 25, 45, 60]

    private enum Keys {
        static let statsDate = "daymark.focus.statsDate"
        static let completedSessionsToday = "daymark.focus.sessionsToday"
        static let focusedMinutesToday = "daymark.focus.minutesToday"
        static let focusMinutes = "daymark.focus.focusMinutes"
        static let shortBreakMinutes = "daymark.focus.shortBreakMinutes"
        static let longBreakMinutes = "daymark.focus.longBreakMinutes"
        static let autoCompleteLinkedHabit = "daymark.focus.autoCompleteLinkedHabit"
        static let soundEnabled = "daymark.focus.soundEnabled"
        static let notificationsEnabled = "daymark.focus.notificationsEnabled"
        static let autoStartBreak = "daymark.focus.autoStartBreak"
        static let autoStartNextFocus = "daymark.focus.autoStartNextFocus"
    }

    private let defaults: UserDefaults
    @ObservationIgnored
    private var tickTask: Task<Void, Never>?
    @ObservationIgnored
    private var endDate: Date?

    private(set) var phase: FocusPhase = .focus
    private(set) var focusMinutes: Int = 25
    private(set) var shortBreakMinutes: Int = 5
    private(set) var longBreakMinutes: Int = 15
    private(set) var totalSeconds: Int = 25 * 60
    private(set) var remainingSeconds: Int = 25 * 60
    private(set) var isRunning: Bool = false

    var linkedHabitID: UUID? = nil

    var autoCompleteLinkedHabit: Bool {
        didSet {
            guard oldValue != autoCompleteLinkedHabit else { return }
            defaults.set(autoCompleteLinkedHabit, forKey: Keys.autoCompleteLinkedHabit)
        }
    }

    var soundEnabled: Bool {
        didSet {
            guard oldValue != soundEnabled else { return }
            defaults.set(soundEnabled, forKey: Keys.soundEnabled)
        }
    }

    var notificationsEnabled: Bool {
        didSet {
            guard oldValue != notificationsEnabled else { return }
            defaults.set(notificationsEnabled, forKey: Keys.notificationsEnabled)
        }
    }

    var autoStartBreak: Bool {
        didSet {
            guard oldValue != autoStartBreak else { return }
            defaults.set(autoStartBreak, forKey: Keys.autoStartBreak)
        }
    }

    var autoStartNextFocus: Bool {
        didSet {
            guard oldValue != autoStartNextFocus else { return }
            defaults.set(autoStartNextFocus, forKey: Keys.autoStartNextFocus)
        }
    }

    private(set) var completedSessionsToday: Int = 0
    private(set) var focusedMinutesToday: Int = 0

    /// Called when a Focus phase completes, passing the optional linked habit ID if auto-complete is enabled.
    var onFocusSessionCompleted: ((UUID?) -> Void)?

    var progress: Double {
        guard totalSeconds > 0 else { return 0 }
        let elapsed = max(0, totalSeconds - remainingSeconds)
        return min(1.0, max(0.0, Double(elapsed) / Double(totalSeconds)))
    }

    var formattedRemaining: String {
        let mins = remainingSeconds / 60
        let secs = remainingSeconds % 60
        return String(format: "%02d:%02d", mins, secs)
    }

    var hasActiveSessionInProgress: Bool {
        isRunning || remainingSeconds < totalSeconds
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        let storedFocus = defaults.object(forKey: Keys.focusMinutes) as? Int ?? FocusPhase.focus.defaultMinutes
        let storedShort = defaults.object(forKey: Keys.shortBreakMinutes) as? Int ?? FocusPhase.shortBreak.defaultMinutes
        let storedLong = defaults.object(forKey: Keys.longBreakMinutes) as? Int ?? FocusPhase.longBreak.defaultMinutes

        let clampedFocus = min(max(storedFocus, 1), 180)
        self.focusMinutes = clampedFocus
        self.shortBreakMinutes = min(max(storedShort, 1), 60)
        self.longBreakMinutes = min(max(storedLong, 1), 90)
        self.totalSeconds = clampedFocus * 60
        self.remainingSeconds = clampedFocus * 60

        self.autoCompleteLinkedHabit = defaults.object(forKey: Keys.autoCompleteLinkedHabit) != nil
            ? defaults.bool(forKey: Keys.autoCompleteLinkedHabit)
            : true
        self.soundEnabled = defaults.object(forKey: Keys.soundEnabled) != nil
            ? defaults.bool(forKey: Keys.soundEnabled)
            : true
        self.notificationsEnabled = defaults.object(forKey: Keys.notificationsEnabled) != nil
            ? defaults.bool(forKey: Keys.notificationsEnabled)
            : true
        self.autoStartBreak = defaults.object(forKey: Keys.autoStartBreak) != nil
            ? defaults.bool(forKey: Keys.autoStartBreak)
            : false
        self.autoStartNextFocus = defaults.object(forKey: Keys.autoStartNextFocus) != nil
            ? defaults.bool(forKey: Keys.autoStartNextFocus)
            : false

        loadTodayStats()
    }

    deinit {
        tickTask?.cancel()
    }

    // MARK: - Controls

    func durationMinutes(for targetPhase: FocusPhase) -> Int {
        switch targetPhase {
        case .focus: return focusMinutes
        case .shortBreak: return shortBreakMinutes
        case .longBreak: return longBreakMinutes
        }
    }

    func selectPhase(_ newPhase: FocusPhase) {
        pause()
        phase = newPhase
        let minutes = durationMinutes(for: newPhase)
        totalSeconds = minutes * 60
        remainingSeconds = totalSeconds
    }

    func selectFocusDuration(minutes: Int) {
        let clamped = min(max(minutes, 1), 180)
        focusMinutes = clamped
        defaults.set(clamped, forKey: Keys.focusMinutes)
        if phase == .focus && !isRunning {
            totalSeconds = clamped * 60
            remainingSeconds = totalSeconds
        }
    }

    func selectShortBreakDuration(minutes: Int) {
        let clamped = min(max(minutes, 1), 60)
        shortBreakMinutes = clamped
        defaults.set(clamped, forKey: Keys.shortBreakMinutes)
        if phase == .shortBreak && !isRunning {
            totalSeconds = clamped * 60
            remainingSeconds = totalSeconds
        }
    }

    func selectLongBreakDuration(minutes: Int) {
        let clamped = min(max(minutes, 1), 90)
        longBreakMinutes = clamped
        defaults.set(clamped, forKey: Keys.longBreakMinutes)
        if phase == .longBreak && !isRunning {
            totalSeconds = clamped * 60
            remainingSeconds = totalSeconds
        }
    }

    func resetSettingsToDefaults() {
        pause()
        selectFocusDuration(minutes: FocusPhase.focus.defaultMinutes)
        selectShortBreakDuration(minutes: FocusPhase.shortBreak.defaultMinutes)
        selectLongBreakDuration(minutes: FocusPhase.longBreak.defaultMinutes)
        autoCompleteLinkedHabit = true
        soundEnabled = true
        notificationsEnabled = true
        autoStartBreak = false
        autoStartNextFocus = false
        remainingSeconds = totalSeconds
    }

    func startOrResume() {
        guard !isRunning else { return }
        if remainingSeconds <= 0 {
            remainingSeconds = totalSeconds
        }
        endDate = Date().addingTimeInterval(TimeInterval(remainingSeconds))
        isRunning = true
        requestNotificationPermissionIfNeeded()
        startTimer()
    }

    func pause() {
        guard isRunning else { return }
        syncRemainingFromClock()
        isRunning = false
        endDate = nil
        tickTask?.cancel()
        tickTask = nil
    }

    func reset() {
        pause()
        remainingSeconds = totalSeconds
    }

    func skipPhase() {
        let nextPhase: FocusPhase = (phase == .focus) ? .shortBreak : .focus
        selectPhase(nextPhase)
    }

    func tick(now: Date = Date()) {
        guard isRunning else { return }
        syncRemainingFromClock(now: now)
        if remainingSeconds <= 0 {
            handlePhaseCompleted()
        }
    }

    // MARK: - Internal

    private func startTimer() {
        tickTask?.cancel()
        tickTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled, let self, self.isRunning else { break }
                self.tick()
            }
        }
    }

    private func syncRemainingFromClock(now: Date = Date()) {
        guard let endDate else { return }
        let left = Int(ceil(endDate.timeIntervalSince(now)))
        remainingSeconds = max(0, left)
    }

    private func handlePhaseCompleted() {
        let finishedPhase = phase
        let completedMinutes = max(1, totalSeconds / 60)

        isRunning = false
        endDate = nil
        tickTask?.cancel()
        tickTask = nil
        remainingSeconds = 0

        if soundEnabled {
            NSSound(named: NSSound.Name("Glass"))?.play()
        }
        if notificationsEnabled {
            sendCompletionNotification(for: finishedPhase)
        }

        if finishedPhase == .focus {
            syncTodayStatsDateIfNeeded()
            completedSessionsToday += 1
            focusedMinutesToday += completedMinutes
            saveTodayStats()

            let habitToComplete = autoCompleteLinkedHabit ? linkedHabitID : nil
            onFocusSessionCompleted?(habitToComplete)

            // Advance smoothly to Short Break ready to start
            phase = .shortBreak
            totalSeconds = durationMinutes(for: .shortBreak) * 60
            remainingSeconds = totalSeconds
            if autoStartBreak {
                startOrResume()
            }
        } else {
            // Advance back to Focus ready to start
            phase = .focus
            totalSeconds = durationMinutes(for: .focus) * 60
            remainingSeconds = totalSeconds
            if autoStartNextFocus {
                startOrResume()
            }
        }
    }

    private func loadTodayStats() {
        let todayKey = HabitDateCodec.dateString(from: Date())
        if defaults.string(forKey: Keys.statsDate) == todayKey {
            completedSessionsToday = defaults.integer(forKey: Keys.completedSessionsToday)
            focusedMinutesToday = defaults.integer(forKey: Keys.focusedMinutesToday)
        } else {
            completedSessionsToday = 0
            focusedMinutesToday = 0
            defaults.set(todayKey, forKey: Keys.statsDate)
            defaults.set(0, forKey: Keys.completedSessionsToday)
            defaults.set(0, forKey: Keys.focusedMinutesToday)
        }
    }

    private func syncTodayStatsDateIfNeeded() {
        let todayKey = HabitDateCodec.dateString(from: Date())
        if defaults.string(forKey: Keys.statsDate) != todayKey {
            completedSessionsToday = 0
            focusedMinutesToday = 0
            defaults.set(todayKey, forKey: Keys.statsDate)
        }
    }

    private func saveTodayStats() {
        let todayKey = HabitDateCodec.dateString(from: Date())
        defaults.set(todayKey, forKey: Keys.statsDate)
        defaults.set(completedSessionsToday, forKey: Keys.completedSessionsToday)
        defaults.set(focusedMinutesToday, forKey: Keys.focusedMinutesToday)
    }

    private func requestNotificationPermissionIfNeeded() {
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else {
            return
        }
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .notDetermined else { return }
            center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
        }
    }

    private func sendCompletionNotification(for finishedPhase: FocusPhase) {
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else {
            return
        }
        let content = UNMutableNotificationContent()
        if finishedPhase == .focus {
            content.title = "Focus session complete"
            content.body = "Nice work — take a \(shortBreakMinutes)-minute break."
        } else {
            content.title = "Break complete"
            content.body = "Ready for your next focus session."
        }
        content.sound = .default
        let request = UNNotificationRequest(
            identifier: "daymark.focus.\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }
}
