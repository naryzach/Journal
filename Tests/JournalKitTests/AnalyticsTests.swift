import XCTest
@testable import JournalKit

final class AnalyticsTests: XCTestCase {
    func testStreakCalculation() {
        let todayEpoch = Int64(Date().timeIntervalSince1970 / 86400)
        let e1 = JournalEntry(journalId: "personal", dayEpoch: todayEpoch)
        let e2 = JournalEntry(journalId: "personal", dayEpoch: todayEpoch - 1)
        let e3 = JournalEntry(journalId: "personal", dayEpoch: todayEpoch - 2)

        let stats = JournalAnalytics.computeStats(entries: [e1, e2, e3])
        XCTAssertEqual(stats.currentStreakDays, 3)
        XCTAssertEqual(stats.longestStreakDays, 3)
    }

    func testHabitStreakCalculation() {
        let todayEpoch = Int64(Date().timeIntervalSince1970 / 86400)
        let r1 = HabitRecord(habitId: "read", dayEpoch: todayEpoch, completed: true)
        let r2 = HabitRecord(habitId: "read", dayEpoch: todayEpoch - 1, completed: true)

        let streak = JournalAnalytics.habitStreak(habitId: "read", records: [r1, r2])
        XCTAssertEqual(streak, 2)
    }
}
