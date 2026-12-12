import Foundation
import XCTest
@testable import Daymark

@MainActor
final class HabitStoreTests: XCTestCase {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("DaymarkHabitStoreTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func testSeedsThreeSampleHabitsOnFirstLaunchOnly() throws {
        let tempDir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = HabitStore(storageDirectory: tempDir, seedDefaultsIfMissing: true)
        XCTAssertEqual(store.activeHabits.count, 3)

        let fileURL = tempDir.appendingPathComponent("habits.json")
        XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL.path))

        // Add a custom habit and verify reload restores persisted state instead of re-seeding
        store.addHabit(name: "Hydrate", category: "Health")
        let reloaded = HabitStore(storageDirectory: tempDir, seedDefaultsIfMissing: true)
        XCTAssertEqual(reloaded.activeHabits.count, 4)
        XCTAssertTrue(reloaded.activeHabits.contains(where: { $0.name == "Hydrate" }))
    }

    func testStreakAndCompletionRateCalculations() throws {
        let tempDir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = HabitStore(storageDirectory: tempDir, seedDefaultsIfMissing: false)
        let habit = store.addHabit(name: "Gym")
        let cal = Calendar.current
        let ref = HabitDateCodec.date(from: "2026-12-03", calendar: cal)!

        // 3-day current streak ending today, plus an earlier 4-day streak
        for offset in [0, 1, 2, 10, 11, 12, 13] {
            let d = cal.date(byAdding: .day, value: -offset, to: ref)!
            store.setCompleted(true, habitId: habit.id, date: d)
        }

        let stats = store.stats(for: habit.id, referenceDate: ref, calendar: cal)
        XCTAssertTrue(stats.completedToday)
        XCTAssertEqual(stats.currentStreak, 3)
        XCTAssertEqual(stats.longestStreak, 4)
        XCTAssertEqual(stats.completionRate30Days, 7.0 / 30.0, accuracy: 0.001)
    }

    func testCanvasSnapshotGeneratesMonthlyDashboard() throws {
        let tempDir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = HabitStore(storageDirectory: tempDir, seedDefaultsIfMissing: true)
        let ref = HabitDateCodec.date(from: "2026-12-03")!
        let snapshot = store.makeCanvasSnapshot(referenceDate: ref)

        XCTAssertEqual(snapshot.todayDate, "2026-12-03")
        XCTAssertEqual(snapshot.monthDashboard.daysInMonth, 31)
        XCTAssertEqual(snapshot.monthDashboard.todayDay, 3)
        XCTAssertEqual(snapshot.monthDashboard.habits.count, 3)
        XCTAssertEqual(snapshot.monthDashboard.dailyPercentages.count, 31)
    }
}
