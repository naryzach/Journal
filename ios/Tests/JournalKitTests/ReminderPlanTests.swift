import XCTest
@testable import JournalKit

final class ReminderPlanTests: XCTestCase {
    /// A Thursday.
    private let today: Int64 = EpochDay.from(year: 2026, month: 12, day: 24)

    private func settings(days: Int = 127) -> AppSettings {
        var settings = AppSettings()
        settings.reminderEnabled = true
        settings.reminderDays = days
        settings.reminderHour = 21
        settings.reminderMinute = 5
        return settings
    }

    func testEveryDayAndSomeDays() {
        let daily = ReminderPlan.make(settings: settings(), habits: [], wroteToday: false, today: today)
        XCTAssertEqual(daily.count, 1)
        XCTAssertNil(daily.first?.weekday)
        XCTAssertEqual(daily.first?.hour, 21)
        XCTAssertEqual(daily.first?.minute, 5)
        // Monday and Sunday.
        let some = ReminderPlan.make(settings: settings(days: 0b1000001), habits: [], wroteToday: false, today: today)
        XCTAssertEqual(some.map(\.weekday), [1, 7])
        XCTAssertEqual(ReminderPlan.make(settings: AppSettings(), habits: [], wroteToday: false, today: today), [])
    }

    func testNoReminderTodayWhenSomethingIsWritten() {
        XCTAssertEqual(EpochDay.isoWeekday(for: today), 4)
        let plan = ReminderPlan.make(settings: settings(), habits: [], wroteToday: true, today: today)
        XCTAssertEqual(plan.compactMap(\.weekday), [1, 2, 3, 5, 6, 7])
        XCTAssertEqual(plan.compactMap(\.onlyOn), [today + 7])
        var always = settings()
        always.reminderSkipIfWritten = false
        XCTAssertEqual(ReminderPlan.make(settings: always, habits: [], wroteToday: true, today: today).count, 1)
    }

    func testHabits() {
        func habit(_ id: String, _ time: String?, _ change: (inout Habit) -> Void = { _ in }) -> Habit {
            var habit = Habit(id: id, name: "Run")
            habit.reminderTime = time
            change(&habit)
            return habit
        }
        let plan = ReminderPlan.make(settings: AppSettings(), habits: [
            habit("a", "07:30"),
            habit("b", nil),
            habit("c", "25:00"),
            habit("d", "08:00") { $0.archived = true },
            habit("e", "18:00") { $0.frequencyType = .specificDays; $0.daysOfWeek = 0b0000110 },
        ], wroteToday: false, today: today)
        XCTAssertEqual(plan.map(\.id), ["a", "e.2", "e.3"].map { ReminderPlan.habitPrefix + $0 })
        XCTAssertEqual(plan.first?.minute, 30)
        // iOS drops what is over its limit, so the plan stays below it.
        let many = (0..<100).map { habit("h\($0)", "09:00") }
        XCTAssertEqual(ReminderPlan.make(settings: settings(), habits: many, wroteToday: false, today: today).count, 60)
    }
}
