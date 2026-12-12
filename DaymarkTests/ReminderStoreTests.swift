import Foundation
import XCTest
@testable import Daymark

final class ReminderStoreTests: XCTestCase {
    func testDueLabelFormattingAndOverdueDetection() {
        let cal = Calendar.current
        let ref = cal.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 15, minute: 0))!

        // Yesterday -> Overdue
        let yesterday = cal.date(byAdding: .day, value: -1, to: ref)!
        let overdue = ReminderFormatting.makeDueLabel(
            dueDate: yesterday,
            hasTime: false,
            isCompleted: false,
            referenceDate: ref,
            calendar: cal
        )
        XCTAssertTrue(overdue.isOverdue)
        XCTAssertFalse(overdue.isDueToday)
        XCTAssertTrue((overdue.label ?? "").contains("Overdue"))

        // Same day earlier time -> Today + Overdue
        let earlierToday = cal.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 9, minute: 30))!
        let todayOverdue = ReminderFormatting.makeDueLabel(
            dueDate: earlierToday,
            hasTime: true,
            isCompleted: false,
            referenceDate: ref,
            calendar: cal
        )
        XCTAssertTrue(todayOverdue.isOverdue)
        XCTAssertTrue(todayOverdue.isDueToday)
        XCTAssertTrue((todayOverdue.label ?? "").hasPrefix("Today ·"))

        // Completed item is never marked overdue
        let completedPast = ReminderFormatting.makeDueLabel(
            dueDate: yesterday,
            hasTime: false,
            isCompleted: true,
            referenceDate: ref,
            calendar: cal
        )
        XCTAssertFalse(completedPast.isOverdue)

        // Tomorrow
        let tomorrow = cal.date(byAdding: .day, value: 1, to: ref)!
        let tomorrowFmt = ReminderFormatting.makeDueLabel(
            dueDate: tomorrow,
            hasTime: false,
            isCompleted: false,
            referenceDate: ref,
            calendar: cal
        )
        XCTAssertEqual(tomorrowFmt.label, "Tomorrow")
        XCTAssertFalse(tomorrowFmt.isOverdue)

        // Future date with time includes both date and time
        let futureWithTime = cal.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 14, minute: 30))!
        let futureFmt = ReminderFormatting.makeDueLabel(
            dueDate: futureWithTime,
            hasTime: true,
            isCompleted: false,
            referenceDate: ref,
            calendar: cal
        )
        XCTAssertTrue((futureFmt.label ?? "").contains("Dec 10 ·"))
        XCTAssertFalse(futureFmt.isOverdue)
        XCTAssertFalse(futureFmt.isDueToday)

        let dateOnlyComps = ReminderFormatting.dueDateComponents(for: futureWithTime, hasTime: false, calendar: cal)
        XCTAssertNil(dateOnlyComps.hour)
        XCTAssertEqual(dateOnlyComps.day, 10)

        let dateTimeComps = ReminderFormatting.dueDateComponents(for: futureWithTime, hasTime: true, calendar: cal)
        XCTAssertEqual(dateTimeComps.hour, 14)
        XCTAssertEqual(dateTimeComps.minute, 30)
    }

    func testSortOrderPrioritizesIncompleteOverdueThenTodayThenUpcoming() {
        let items = [
            ReminderItem(id: "4", title: "Done task", listTitle: "Personal", listColorHex: nil, dueDate: nil, dueLabel: nil, isOverdue: false, isDueToday: false, isCompleted: true, priority: 0),
            ReminderItem(id: "3", title: "No date", listTitle: "Personal", listColorHex: nil, dueDate: nil, dueLabel: nil, isOverdue: false, isDueToday: false, isCompleted: false, priority: 0),
            ReminderItem(id: "2", title: "Today task", listTitle: "Work", listColorHex: nil, dueDate: Date(), dueLabel: "Today", isOverdue: false, isDueToday: true, isCompleted: false, priority: 0),
            ReminderItem(id: "1", title: "Overdue task", listTitle: "Work", listColorHex: nil, dueDate: Date(timeIntervalSinceNow: -86400), dueLabel: "Overdue · Dec 3", isOverdue: true, isDueToday: false, isCompleted: false, priority: 0)
        ]

        let sorted = ReminderFormatting.sortReminders(items)
        XCTAssertEqual(sorted.map(\.id), ["1", "2", "3", "4"])
    }
}
