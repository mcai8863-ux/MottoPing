import XCTest
@testable import MottoPingCore

final class ReminderScheduleCalculatorTests: XCTestCase {
    func testUpcomingDatesStayInsideWindow() throws {
        let calendar = fixedCalendar()
        let start = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 7, day: 17, hour: 8)))
        let plan = ReminderPlanValue(
            intervalMinutes: 60,
            startMinuteOfDay: 9 * 60,
            endMinuteOfDay: 11 * 60,
            repeatWeekdays: Set(1...7)
        )

        let dates = ReminderScheduleCalculator.upcomingDates(
            for: plan,
            after: start,
            calendar: calendar,
            limit: 3
        )

        XCTAssertEqual(dates.map { calendar.component(.hour, from: $0) }, [9, 10, 11])
    }

    func testMatchingStartAndEndSchedulesOnlyAtThatTime() throws {
        let calendar = fixedCalendar()
        let start = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 7, day: 17, hour: 19)))
        let plan = ReminderPlanValue(
            intervalMinutes: 60,
            startMinuteOfDay: 23 * 60,
            endMinuteOfDay: 23 * 60,
            repeatWeekdays: Set(1...7)
        )

        let dates = ReminderScheduleCalculator.upcomingDates(
            for: plan,
            after: start,
            calendar: calendar,
            limit: 2
        )

        XCTAssertEqual(dates.map { calendar.component(.hour, from: $0) }, [23, 23])
        XCTAssertEqual(dates.map { calendar.component(.day, from: $0) }, [17, 18])
        XCTAssertEqual(ReminderScheduleCalculator.estimatedOccurrencesPerDay(for: plan), 1)
    }

    func testSameMinutePlansAreMergedAndSpecificPlanWins() throws {
        let calendar = fixedCalendar()
        let start = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 7, day: 17, hour: 8)))
        let broad = ReminderPlanValue(createdAt: Date(timeIntervalSince1970: 0))
        let specific = ReminderPlanValue(
            categoryID: UUID(),
            createdAt: Date(timeIntervalSince1970: 1)
        )

        let merged = ReminderScheduleCalculator.mergedUpcomingDates(
            for: [broad, specific],
            after: start,
            calendar: calendar,
            limit: 1
        )

        XCTAssertEqual(merged.first?.plan.id, specific.id)
    }

    func testOvernightWindowSchedulesAfterMidnight() throws {
        let calendar = fixedCalendar()
        let start = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 7, day: 17, hour: 22, minute: 30)))
        let plan = ReminderPlanValue(
            intervalMinutes: 60,
            startMinuteOfDay: 22 * 60,
            endMinuteOfDay: 2 * 60,
            repeatWeekdays: Set(1...7)
        )

        let dates = ReminderScheduleCalculator.upcomingDates(
            for: plan,
            after: start,
            calendar: calendar,
            limit: 4
        )

        XCTAssertEqual(dates.map { calendar.component(.hour, from: $0) }, [23, 0, 1, 2])
    }

    func testOvernightWindowStillRunsOnFollowingCalendarDay() throws {
        let calendar = fixedCalendar()
        let fridayOnly = Set([6])
        let start = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 7, day: 18, hour: 0, minute: 30)))
        let plan = ReminderPlanValue(
            intervalMinutes: 60,
            startMinuteOfDay: 22 * 60,
            endMinuteOfDay: 2 * 60,
            repeatWeekdays: fridayOnly
        )

        let dates = ReminderScheduleCalculator.upcomingDates(
            for: plan,
            after: start,
            calendar: calendar,
            limit: 2
        )

        XCTAssertEqual(dates.map { calendar.component(.hour, from: $0) }, [1, 2])
    }

    private func fixedCalendar() -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }
}
