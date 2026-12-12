import Foundation
import SwiftUI

enum HabitDateCodec {
    static func dateString(from date: Date, calendar: Calendar = .current) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        let y = comps.year ?? 1970
        let m = comps.month ?? 1
        let d = comps.day ?? 1
        return String(format: "%04d-%02d-%02d", y, m, d)
    }

    static func date(from string: String, calendar: Calendar = .current) -> Date? {
        let parts = string.split(separator: "-")
        guard parts.count == 3,
              let y = Int(parts[0]),
              let m = Int(parts[1]),
              let d = Int(parts[2]) else {
            return nil
        }
        var comps = DateComponents()
        comps.year = y
        comps.month = m
        comps.day = d
        comps.hour = 12
        return calendar.date(from: comps)
    }

    static func addingDays(_ days: Int, to string: String, calendar: Calendar = .current) -> String? {
        guard let base = date(from: string, calendar: calendar),
              let shifted = calendar.date(byAdding: .day, value: days, to: base) else {
            return nil
        }
        return dateString(from: shifted, calendar: calendar)
    }
}

enum HabitAccentColor: String, CaseIterable, Identifiable, Codable, Sendable {
    case gold
    case amber
    case coral
    case emerald
    case sky
    case silver

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .gold: return "Gold"
        case .amber: return "Amber"
        case .coral: return "Coral"
        case .emerald: return "Emerald"
        case .sky: return "Sky"
        case .silver: return "Silver"
        }
    }

    var hexString: String {
        switch self {
        case .gold: return "#F5B942"
        case .amber: return "#F59E0B"
        case .coral: return "#FB7185"
        case .emerald: return "#34D399"
        case .sky: return "#38BDF8"
        case .silver: return "#E4E4E7"
        }
    }

    var swiftUIColor: Color {
        switch self {
        case .gold: return Color(red: 0.96, green: 0.73, blue: 0.26)
        case .amber: return Color(red: 0.96, green: 0.62, blue: 0.04)
        case .coral: return Color(red: 0.98, green: 0.44, blue: 0.52)
        case .emerald: return Color(red: 0.20, green: 0.83, blue: 0.60)
        case .sky: return Color(red: 0.22, green: 0.74, blue: 0.97)
        case .silver: return Color(red: 0.89, green: 0.89, blue: 0.91)
        }
    }
}

struct Habit: Identifiable, Codable, Sendable, Equatable, Hashable {
    var id: UUID
    var name: String
    var category: String
    var targetDaysPerWeek: Int
    var accentColor: HabitAccentColor
    var createdAt: Date
    var archived: Bool
    var sortOrder: Int

    init(
        id: UUID = UUID(),
        name: String,
        category: String = "Daily",
        targetDaysPerWeek: Int = 7,
        accentColor: HabitAccentColor = .gold,
        createdAt: Date = Date(),
        archived: Bool = false,
        sortOrder: Int = 0
    ) {
        self.id = id
        self.name = name
        self.category = category
        self.targetDaysPerWeek = min(max(targetDaysPerWeek, 1), 7)
        self.accentColor = accentColor
        self.createdAt = createdAt
        self.archived = archived
        self.sortOrder = sortOrder
    }
}

struct HabitLog: Codable, Sendable, Equatable, Hashable {
    var date: String // YYYY-MM-DD
    var habitId: UUID
    var completed: Bool
    var note: String?
    var loggedAt: Date

    init(
        date: String,
        habitId: UUID,
        completed: Bool,
        note: String? = nil,
        loggedAt: Date = Date()
    ) {
        self.date = date
        self.habitId = habitId
        self.completed = completed
        self.note = note
        self.loggedAt = loggedAt
    }
}

struct HabitStats: Sendable, Equatable {
    let currentStreak: Int
    let longestStreak: Int
    let completionRate30Days: Double
    let completedToday: Bool
}

struct CanvasMonthHabitPayload: Codable, Sendable, Equatable {
    let id: String
    let name: String
    let category: String
    let accentHex: String
    let monthGoal: Int
    let completedCount: Int
    let currentStreak: Int
    let days: [Bool]
}

struct CanvasMonthDashboardPayload: Codable, Sendable, Equatable {
    let monthName: String
    let year: Int
    let daysInMonth: Int
    let todayDay: Int
    let weekdayLetters: [String]
    let dateStrings: [String]
    let dailyPercentages: [Double]
    let overallCompletedCount: Int
    let overallGoalCount: Int
    let overallPercent: Int
    let todayCompletedCount: Int
    let habits: [CanvasMonthHabitPayload]
}

struct CanvasSnapshotPayload: Codable, Sendable, Equatable {
    let todayDate: String
    let monthDashboard: CanvasMonthDashboardPayload
    let reminders: [CanvasReminderPayload]
    let totalReminderCount: Int
    let calendarEvents: [CanvasCalendarEventPayload]
    let totalUpcomingEventCount: Int
}
