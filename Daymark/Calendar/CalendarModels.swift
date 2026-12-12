import Foundation

enum CalendarAccessState: Sendable, Equatable {
    case notDetermined
    case authorized
    case denied
    case restricted
}

struct CalendarEventItem: Identifiable, Codable, Sendable, Equatable, Hashable {
    let id: String
    let title: String
    let calendarTitle: String
    let calendarColorHex: String?
    let startDate: Date
    let endDate: Date
    let isAllDay: Bool
    let location: String?
    let timeLabel: String
    let relativeLabel: String
    let isHappeningNow: Bool
}

struct CanvasCalendarEventPayload: Codable, Sendable, Equatable {
    let id: String
    let title: String
    let calendarTitle: String
    let timeLabel: String
    let relativeLabel: String
    let isAllDay: Bool
    let isHappeningNow: Bool
}

enum CalendarFormatting {
    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        formatter.dateStyle = .none
        return formatter
    }()

    nonisolated static func makeLabels(
        startDate: Date,
        endDate: Date,
        isAllDay: Bool,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> (timeLabel: String, relativeLabel: String, isHappeningNow: Bool) {
        if isAllDay {
            let isToday = calendar.isDate(startDate, inSameDayAs: referenceDate)
                || (startDate <= referenceDate && endDate > referenceDate)
            return ("All day", isToday ? "Today" : "Tomorrow", false)
        }

        let isHappeningNow = startDate <= referenceDate && endDate > referenceDate
        let startStr = timeFormatter.string(from: startDate)
        let endStr = timeFormatter.string(from: endDate)
        let timeLabel = "\(startStr) – \(endStr)"

        if isHappeningNow {
            let minsLeft = max(1, Int(ceil(endDate.timeIntervalSince(referenceDate) / 60.0)))
            let relative = minsLeft < 60 ? "\(minsLeft)m left" : "Now"
            return (timeLabel, relative, true)
        }

        let minutesUntil = max(1, Int(ceil(startDate.timeIntervalSince(referenceDate) / 60.0)))
        if !calendar.isDate(startDate, inSameDayAs: referenceDate) {
            return ("Tomorrow · \(startStr)", "Tomorrow", false)
        }
        if minutesUntil < 60 {
            return (timeLabel, "in \(minutesUntil)m", false)
        }
        let hours = minutesUntil / 60
        let mins = minutesUntil % 60
        let relative = mins == 0 ? "in \(hours)h" : "in \(hours)h \(mins)m"
        return (timeLabel, relative, false)
    }

    nonisolated static func sortEvents(_ items: [CalendarEventItem]) -> [CalendarEventItem] {
        items.sorted { lhs, rhs in
            if lhs.isHappeningNow != rhs.isHappeningNow {
                return lhs.isHappeningNow
            }
            if lhs.isAllDay != rhs.isAllDay {
                return !lhs.isAllDay
            }
            if lhs.startDate != rhs.startDate {
                return lhs.startDate < rhs.startDate
            }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }
    }
}
