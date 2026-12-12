import Foundation
import XCTest
@testable import Daymark

@MainActor
final class CalendarStoreTests: XCTestCase {
    func testEventLabelFormattingAndHappeningNow() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let ref = cal.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 10, minute: 0))!

        let ongoingStart = cal.date(byAdding: .minute, value: -15, to: ref)!
        let ongoingEnd = cal.date(byAdding: .minute, value: 30, to: ref)!
        let ongoing = CalendarFormatting.makeLabels(
            startDate: ongoingStart,
            endDate: ongoingEnd,
            isAllDay: false,
            referenceDate: ref,
            calendar: cal
        )
        XCTAssertTrue(ongoing.isHappeningNow)
        XCTAssertEqual(ongoing.relativeLabel, "30m left")

        let soonStart = cal.date(byAdding: .minute, value: 20, to: ref)!
        let soonEnd = cal.date(byAdding: .minute, value: 50, to: ref)!
        let soon = CalendarFormatting.makeLabels(
            startDate: soonStart,
            endDate: soonEnd,
            isAllDay: false,
            referenceDate: ref,
            calendar: cal
        )
        XCTAssertFalse(soon.isHappeningNow)
        XCTAssertEqual(soon.relativeLabel, "in 20m")

        let allDay = CalendarFormatting.makeLabels(
            startDate: cal.startOfDay(for: ref),
            endDate: cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: ref))!,
            isAllDay: true,
            referenceDate: ref,
            calendar: cal
        )
        XCTAssertFalse(allDay.isHappeningNow)
        XCTAssertEqual(allDay.timeLabel, "All day")
        XCTAssertEqual(allDay.relativeLabel, "Today")
    }

    func testSortOrderPrioritizesHappeningNowThenUpcomingTimedThenAllDay() {
        let now = Date()
        let allDay = CalendarEventItem(
            id: "allday",
            title: "Conference",
            calendarTitle: "Work",
            calendarColorHex: nil,
            startDate: now,
            endDate: now.addingTimeInterval(3600 * 12),
            isAllDay: true,
            location: nil,
            timeLabel: "All day",
            relativeLabel: "Today",
            isHappeningNow: false
        )
        let later = CalendarEventItem(
            id: "later",
            title: "Design Review",
            calendarTitle: "Work",
            calendarColorHex: nil,
            startDate: now.addingTimeInterval(3600),
            endDate: now.addingTimeInterval(5400),
            isAllDay: false,
            location: nil,
            timeLabel: "11:00 – 11:30",
            relativeLabel: "in 1h",
            isHappeningNow: false
        )
        let active = CalendarEventItem(
            id: "now",
            title: "Standup",
            calendarTitle: "Work",
            calendarColorHex: nil,
            startDate: now.addingTimeInterval(-300),
            endDate: now.addingTimeInterval(600),
            isAllDay: false,
            location: nil,
            timeLabel: "09:55 – 10:10",
            relativeLabel: "10m left",
            isHappeningNow: true
        )

        let sorted = CalendarFormatting.sortEvents([allDay, later, active])
        XCTAssertEqual(sorted.map(\.id), ["now", "later", "allday"])
    }
}
