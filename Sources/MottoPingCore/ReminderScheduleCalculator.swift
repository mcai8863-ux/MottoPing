import Foundation

public enum ReminderScheduleCalculator {
    public static func upcomingDates(
        for plan: ReminderPlanValue,
        after startDate: Date,
        calendar inputCalendar: Calendar = .current,
        limit: Int
    ) -> [Date] {
        guard plan.enabled,
              plan.intervalMinutes >= 5,
              !plan.repeatWeekdays.isEmpty,
              limit > 0 else { return [] }

        var calendar = inputCalendar
        if calendar.timeZone.identifier.isEmpty {
            calendar.timeZone = .current
        }

        var results: [Date] = []
        var dayStart = calendar.startOfDay(for: startDate)
        if plan.endMinuteOfDay < plan.startMinuteOfDay {
            dayStart = calendar.date(byAdding: .day, value: -1, to: dayStart) ?? dayStart.addingTimeInterval(-86_400)
        }
        var inspectedDays = 0

        while results.count < limit && inspectedDays < 370 {
            defer {
                inspectedDays += 1
                dayStart = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86_400)
            }

            let weekday = calendar.component(.weekday, from: dayStart)
            guard plan.repeatWeekdays.contains(weekday) else { continue }

            let windowStart = date(on: dayStart, minuteOfDay: plan.startMinuteOfDay, calendar: calendar)
            var windowEnd = date(on: dayStart, minuteOfDay: plan.endMinuteOfDay, calendar: calendar)
            if plan.endMinuteOfDay < plan.startMinuteOfDay {
                windowEnd = calendar.date(byAdding: .day, value: 1, to: windowEnd) ?? windowEnd.addingTimeInterval(86_400)
            }

            var candidate = windowStart
            while candidate <= startDate {
                guard let next = calendar.date(byAdding: .minute, value: plan.intervalMinutes, to: candidate) else {
                    break
                }
                candidate = next
            }

            while candidate <= windowEnd && results.count < limit {
                results.append(candidate)
                guard let next = calendar.date(byAdding: .minute, value: plan.intervalMinutes, to: candidate) else {
                    break
                }
                candidate = next
            }
        }

        return results
    }

    public static func mergedUpcomingDates(
        for plans: [ReminderPlanValue],
        after startDate: Date,
        calendar: Calendar = .current,
        limit: Int
    ) -> [(date: Date, plan: ReminderPlanValue)] {
        guard limit > 0 else { return [] }
        let candidates = plans.flatMap { plan in
            upcomingDates(for: plan, after: startDate, calendar: calendar, limit: limit)
                .map { (date: $0, plan: plan) }
        }
        let sorted = candidates.sorted { lhs, rhs in
            if lhs.date == rhs.date {
                let lhsSpecificity = specificity(of: lhs.plan)
                let rhsSpecificity = specificity(of: rhs.plan)
                if lhsSpecificity != rhsSpecificity { return lhsSpecificity > rhsSpecificity }
                return lhs.plan.createdAt < rhs.plan.createdAt
            }
            return lhs.date < rhs.date
        }

        var minuteKeys = Set<Int64>()
        var merged: [(date: Date, plan: ReminderPlanValue)] = []
        for candidate in sorted {
            let minuteKey = Int64(candidate.date.timeIntervalSince1970 / 60)
            guard minuteKeys.insert(minuteKey).inserted else { continue }
            merged.append(candidate)
            if merged.count == limit { break }
        }
        return merged
    }

    public static func estimatedOccurrencesPerDay(for plan: ReminderPlanValue) -> Int {
        guard plan.enabled, plan.intervalMinutes > 0 else { return 0 }
        let duration: Int
        if plan.endMinuteOfDay >= plan.startMinuteOfDay {
            duration = plan.endMinuteOfDay - plan.startMinuteOfDay
        } else {
            duration = 24 * 60 - plan.startMinuteOfDay + plan.endMinuteOfDay
        }
        return max(0, duration / plan.intervalMinutes + 1)
    }

    private static func date(on dayStart: Date, minuteOfDay: Int, calendar: Calendar) -> Date {
        calendar.date(byAdding: .minute, value: minuteOfDay, to: dayStart) ?? dayStart
    }

    private static func specificity(of plan: ReminderPlanValue) -> Int {
        if plan.subcategoryID != nil { return 2 }
        if plan.categoryID != nil { return 1 }
        return 0
    }
}
