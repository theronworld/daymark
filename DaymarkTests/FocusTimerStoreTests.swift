import Foundation
import XCTest
@testable import Daymark

@MainActor
final class FocusTimerStoreTests: XCTestCase {
    func testPresetsAndPhaseSelection() {
        let suiteName = "DaymarkFocusTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = FocusTimerStore(defaults: defaults)
        XCTAssertEqual(store.phase, .focus)
        XCTAssertEqual(store.focusMinutes, 25)
        XCTAssertEqual(store.formattedRemaining, "25:00")
        XCTAssertFalse(store.isRunning)

        store.selectFocusDuration(minutes: 45)
        XCTAssertEqual(store.focusMinutes, 45)
        XCTAssertEqual(store.formattedRemaining, "45:00")

        store.selectPhase(.shortBreak)
        XCTAssertEqual(store.phase, .shortBreak)
        XCTAssertEqual(store.formattedRemaining, "05:00")
    }

    func testCompletionRecordsStatsAndTriggersLinkedHabitCallback() {
        let suiteName = "DaymarkFocusComplete-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = FocusTimerStore(defaults: defaults)
        store.soundEnabled = false
        store.selectFocusDuration(minutes: 15)
        let habitID = UUID()
        store.linkedHabitID = habitID

        var completedHabitID: UUID?
        store.onFocusSessionCompleted = { id in
            completedHabitID = id
        }

        store.startOrResume()
        XCTAssertTrue(store.isRunning)

        // Advance clock past 15-minute end date
        store.tick(now: Date().addingTimeInterval(16 * 60))

        XCTAssertFalse(store.isRunning)
        XCTAssertEqual(store.completedSessionsToday, 1)
        XCTAssertEqual(store.focusedMinutesToday, 15)
        XCTAssertEqual(completedHabitID, habitID)
        XCTAssertEqual(store.phase, .shortBreak)
        XCTAssertEqual(store.formattedRemaining, "05:00")
    }

    func testFocusSettingsPersistAndControlCompletionBehavior() {
        let suiteName = "DaymarkFocusSettings-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = FocusTimerStore(defaults: defaults)
        store.selectFocusDuration(minutes: 50)
        store.selectShortBreakDuration(minutes: 10)
        store.selectLongBreakDuration(minutes: 20)
        store.autoCompleteLinkedHabit = false
        store.soundEnabled = false
        store.notificationsEnabled = false
        store.autoStartBreak = true
        store.autoStartNextFocus = true

        // Verify persistence across a new store instance with the same UserDefaults
        let reloaded = FocusTimerStore(defaults: defaults)
        XCTAssertEqual(reloaded.focusMinutes, 50)
        XCTAssertEqual(reloaded.shortBreakMinutes, 10)
        XCTAssertEqual(reloaded.longBreakMinutes, 20)
        XCTAssertFalse(reloaded.autoCompleteLinkedHabit)
        XCTAssertFalse(reloaded.soundEnabled)
        XCTAssertFalse(reloaded.notificationsEnabled)
        XCTAssertTrue(reloaded.autoStartBreak)
        XCTAssertTrue(reloaded.autoStartNextFocus)

        // When autoCompleteLinkedHabit is false, callback receives nil even when linkedHabitID is set
        reloaded.linkedHabitID = UUID()
        var receivedHabitID: UUID? = UUID()
        reloaded.onFocusSessionCompleted = { id in
            receivedHabitID = id
        }

        reloaded.startOrResume()
        reloaded.tick(now: Date().addingTimeInterval(51 * 60))

        XCTAssertNil(receivedHabitID)
        XCTAssertEqual(reloaded.phase, .shortBreak)
        XCTAssertTrue(reloaded.isRunning)
        XCTAssertEqual(reloaded.formattedRemaining, "10:00")

        reloaded.resetSettingsToDefaults()
        XCTAssertFalse(reloaded.isRunning)
        XCTAssertEqual(reloaded.focusMinutes, 25)
        XCTAssertEqual(reloaded.shortBreakMinutes, 5)
        XCTAssertEqual(reloaded.longBreakMinutes, 15)
        XCTAssertTrue(reloaded.autoCompleteLinkedHabit)
        XCTAssertTrue(reloaded.soundEnabled)
        XCTAssertTrue(reloaded.notificationsEnabled)
        XCTAssertFalse(reloaded.autoStartBreak)
        XCTAssertFalse(reloaded.autoStartNextFocus)
    }
}
