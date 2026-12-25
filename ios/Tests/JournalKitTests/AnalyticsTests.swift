import XCTest
@testable import JournalKit

final class AnalyticsTests: XCTestCase {
    func testStreakCalculation() {
        let today = EpochDay.today()
        let e1 = JournalEntry(journalId: "personal", dayEpoch: today)
        let e2 = JournalEntry(journalId: "personal", dayEpoch: today - 1)
        let e3 = JournalEntry(journalId: "personal", dayEpoch: today - 2)

        let stats = JournalAnalytics.computeStats(entries: [e1, e2, e3], today: today)
        XCTAssertEqual(stats.currentStreakDays, 3)
        XCTAssertEqual(stats.longestStreakDays, 3)
        XCTAssertEqual(stats.writingDays, 3)
    }

    func testStreakAliveIfWroteYesterday() {
        let today = EpochDay.from(year: 2026, month: 6, day: 15)
        let days: Set<Int64> = [today - 1, today - 2, today - 3, today - 10, today - 11]
        let s = JournalAnalytics.streaks(days: days, today: today)
        XCTAssertEqual(s.current, 3)
        XCTAssertEqual(s.longest, 3)
        XCTAssertEqual(s.writingDays, 5)
    }

    func testHabitStreakCalculation() {
        let today = EpochDay.today()
        let r1 = HabitRecord(habitId: "read", dayEpoch: today, completed: true)
        let r2 = HabitRecord(habitId: "read", dayEpoch: today - 1, completed: true)

        let streak = JournalAnalytics.habitStreak(habitId: "read", records: [r1, r2], today: today)
        XCTAssertEqual(streak, 2)
    }

    func testHeatLevelAndTypicalWords() {
        let perDay: [Int64: Int] = [1: 50, 2: 200, 3: 500]
        let typical = JournalAnalytics.typicalWords(perDay)
        XCTAssertEqual(typical, 200)
        XCTAssertEqual(JournalAnalytics.heatLevel(words: 0, typical: 200), 0)
        XCTAssertEqual(JournalAnalytics.heatLevel(words: 50, typical: 200), 1)
        XCTAssertEqual(JournalAnalytics.heatLevel(words: 150, typical: 200), 2)
        XCTAssertEqual(JournalAnalytics.heatLevel(words: 300, typical: 200), 3)
        XCTAssertEqual(JournalAnalytics.heatLevel(words: 500, typical: 200), 4)
    }

    func testMoodSeriesAndSmoothing() {
        let d1 = EpochDay.from(year: 2026, month: 5, day: 1)
        let entries = [
            JournalEntry(journalId: "p", dayEpoch: d1, mood: .bad),
            JournalEntry(journalId: "p", dayEpoch: d1, mood: .good),
            JournalEntry(journalId: "p", dayEpoch: d1 + 1, mood: .great),
        ]
        let series = JournalAnalytics.moodSeries(entries)
        XCTAssertEqual(series.count, 2)
        XCTAssertEqual(series[0].average, 3.0, accuracy: 0.001)
        XCTAssertEqual(series[1].average, 5.0, accuracy: 0.001)

        let smoothed = JournalAnalytics.smooth(series, window: 2)
        XCTAssertEqual(smoothed[1].average, 4.0, accuracy: 0.001)
    }

    func testMonthGridAndByWeekday() {
        // 2026-06-01 is a Monday (ISO 1)
        let gridMon = JournalAnalytics.monthGrid(year: 2026, month: 6, weekStartIso: 1)
        XCTAssertEqual(gridMon.first?.first ?? nil, EpochDay.from(year: 2026, month: 6, day: 1))
        XCTAssertEqual(gridMon.flatMap { $0 }.compactMap { $0 }.count, 30)

        // Starting on Sunday (ISO 7), June 1 should be at column 1 (second slot)
        let gridSun = JournalAnalytics.monthGrid(year: 2026, month: 6, weekStartIso: 7)
        XCTAssertNil(gridSun[0][0])
        XCTAssertEqual(gridSun[0][1], EpochDay.from(year: 2026, month: 6, day: 1))

        let entries = [
            JournalEntry(journalId: "p", dayEpoch: EpochDay.from(year: 2026, month: 6, day: 1), hour: 8),
            JournalEntry(journalId: "p", dayEpoch: EpochDay.from(year: 2026, month: 6, day: 1), hour: 21),
        ]
        let wd = JournalAnalytics.byWeekday(entries)
        XCTAssertEqual(wd[0], 2) // Monday
        let tod = JournalAnalytics.byTimeOfDay(entries)
        XCTAssertEqual(tod[.morning], 1)
        XCTAssertEqual(tod[.evening], 1)
    }
}
