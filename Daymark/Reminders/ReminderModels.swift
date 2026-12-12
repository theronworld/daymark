import Foundation

enum ReminderAccessState: Sendable, Equatable {
    case notDetermined
    case authorized
    case denied
    case restricted
}

struct ReminderItem: Identifiable, Codable, Sendable, Equatable, Hashable {
    let id: String
    let title: String
    let listTitle: String
    let listColorHex: String?
    let dueDate: Date?
    let hasTime: Bool
    let dueLabel: String?
    let isOverdue: Bool
    let isDueToday: Bool
    let isCompleted: Bool
    let priority: Int

    init(
        id: String,
        title: String,
        listTitle: String,
        listColorHex: String?,
        dueDate: Date?,
        hasTime: Bool = false,
        dueLabel: String?,
        isOverdue: Bool,
        isDueToday: Bool,
        isCompleted: Bool,
        priority: Int
    ) {
        self.id = id
        self.title = title
        self.listTitle = listTitle
        self.listColorHex = listColorHex
        self.dueDate = dueDate
        self.hasTime = hasTime
        self.dueLabel = dueLabel
        self.isOverdue = isOverdue
        self.isDueToday = isDueToday
        self.isCompleted = isCompleted
        self.priority = priority
    }
}

struct CanvasReminderPayload: Codable, Sendable, Equatable {
    let id: String
    let title: String
    let listTitle: String
    let dueLabel: String?
    let isOverdue: Bool
    let isCompleted: Bool
}

enum ReminderFormatting {
    nonisolated static func makeDueLabel(
        dueDate: Date?,
        hasTime: Bool,
        isCompleted: Bool,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> (label: String?, isOverdue: Bool, isDueToday: Bool) {
        guard let dueDate else {
            return (nil, false, false)
        }

        let isDueToday = calendar.isDate(dueDate, inSameDayAs: referenceDate)
        let startOfToday = calendar.startOfDay(for: referenceDate)
        let isOverdue: Bool
        if isCompleted {
            isOverdue = false
        } else if hasTime {
            isOverdue = dueDate < referenceDate
        } else {
            isOverdue = calendar.startOfDay(for: dueDate) < startOfToday
        }

        if isDueToday {
            if hasTime {
                let timeFormatter = DateFormatter()
                timeFormatter.timeStyle = .short
                timeFormatter.dateStyle = .none
                return ("Today · \(timeFormatter.string(from: dueDate))", isOverdue, true)
            }
            return ("Today", isOverdue, true)
        }

        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: startOfToday),
           calendar.isDate(dueDate, inSameDayAs: tomorrow) {
            if hasTime {
                let timeFormatter = DateFormatter()
                timeFormatter.timeStyle = .short
                timeFormatter.dateStyle = .none
                return ("Tomorrow · \(timeFormatter.string(from: dueDate))", false, false)
            }
            return ("Tomorrow", false, false)
        }

        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "MMM d"
        let base = dateFormatter.string(from: dueDate)
        if isOverdue {
            return ("Overdue · \(base)", true, false)
        }
        if hasTime {
            let timeFormatter = DateFormatter()
            timeFormatter.timeStyle = .short
            timeFormatter.dateStyle = .none
            return ("\(base) · \(timeFormatter.string(from: dueDate))", false, false)
        }
        return (base, false, false)
    }

    nonisolated static func dueDateComponents(
        for date: Date,
        hasTime: Bool,
        calendar: Calendar = .current
    ) -> DateComponents {
        if hasTime {
            return calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        }
        return calendar.dateComponents([.year, .month, .day], from: date)
    }

    nonisolated static func sortReminders(_ items: [ReminderItem]) -> [ReminderItem] {
        items.sorted { lhs, rhs in
            if lhs.isCompleted != rhs.isCompleted {
                return !lhs.isCompleted
            }
            if lhs.isOverdue != rhs.isOverdue {
                return lhs.isOverdue
            }
            if lhs.isDueToday != rhs.isDueToday {
                return lhs.isDueToday
            }
            switch (lhs.dueDate, rhs.dueDate) {
            case let (lDate?, rDate?):
                if lDate != rDate {
                    return lDate < rDate
                }
            case (.some, .none):
                return true
            case (.none, .some):
                return false
            case (.none, .none):
                break
            }
            if lhs.priority != rhs.priority {
                let lp = lhs.priority == 0 ? 99 : lhs.priority
                let rp = rhs.priority == 0 ? 99 : rhs.priority
                if lp != rp {
                    return lp < rp
                }
            }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }
    }
}
