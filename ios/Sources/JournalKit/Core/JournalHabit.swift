import Foundation

/// What one day of journaling adds up to: entries with content, and total words across all of them.
public struct JournalDay: Equatable, Sendable {
    public let entries: Int
    public let words: Int

    public init(entries: Int, words: Int) {
        self.entries = entries
        self.words = words
    }
}

/// What to do with a journal-linked habit's record for one day.
public enum JournalHabitAction: Equatable, Sendable {
    case keep
    case write(value: Double, completed: Bool)
    case remove
}

/// Direct Swift port of Android `JournalHabit.kt` (commit 9f73756).
///
/// A habit that is "linked to journaling" fills itself in from the entries written that day:
/// - A yes/no habit is checked off once there is an entry with content on that day;
/// - A numeric habit counts the words written across entries on that day, and completes when reaching `targetValue`.
///
/// Only today's record (or a future day's) follows entries downward (`mayLower == true`).
/// Past days are only ever raised so trimming or deleting an old entry never erases a historical streak.
public enum JournalHabit {
    public static func plan(
        habit: Habit,
        existing: HabitRecord?,
        day: JournalDay,
        mayLower: Bool
    ) -> JournalHabitAction {
        let target = max(habit.targetValue, 1.0)

        if habit.type == .numeric {
            if day.words > 0 {
                let words = Double(day.words)
                let value = mayLower ? words : max(words, existing?.value ?? 0.0)
                let completed = value >= target
                if let ex = existing, ex.value == value, ex.completed == completed {
                    return .keep
                }
                return .write(value: value, completed: completed)
            }
            return clear(existing: existing, mayLower: mayLower) { $0.value > 0.0 || $0.completed }
        }

        if day.entries > 0 {
            if existing?.completed == true { return .keep }
            return .write(value: target, completed: true)
        }
        return clear(existing: existing, mayLower: mayLower) { $0.completed }
    }

    private static func clear(
        existing: HabitRecord?,
        mayLower: Bool,
        hasProgress: (HabitRecord) -> Bool
    ) -> JournalHabitAction {
        guard mayLower, let ex = existing, hasProgress(ex) else { return .keep }
        if ex.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .remove
        }
        return .write(value: 0.0, completed: false)
    }

    /// Checks whether a habit is scheduled on `dayEpoch` (matches `HabitRepository.isScheduledOn`).
    public static func isScheduledOn(_ habit: Habit, dayEpoch: Int64) -> Bool {
        switch habit.frequencyType {
        case .everyDay:
            return true
        case .specificDays:
            let isoDow = EpochDay.isoWeekday(for: dayEpoch) // 1 (Mon) .. 7 (Sun)
            let mask = 1 << (isoDow - 1)
            return (habit.daysOfWeek & mask) != 0
        case .daysPerWeek:
            return true
        }
    }

    /// Calculates `(currentStreak, bestStreak)` respecting scheduled days.
    public static func calculateStreaks(
        habit: Habit,
        records: [HabitRecord],
        todayEpoch: Int64 = EpochDay.today()
    ) -> (current: Int, best: Int) {
        let completedDays = Set(records.filter(\.completed).map(\.dayEpoch))
        if completedDays.isEmpty { return (0, 0) }

        let todayScheduled = isScheduledOn(habit, dayEpoch: todayEpoch)
        let todayDone = completedDays.contains(todayEpoch)
        let checkDay = (todayDone || !todayScheduled) ? todayEpoch : todayEpoch - 1

        // Without a single day to do it on there is nothing to count, and the search below would never end.
        guard habit.frequencyType != .specificDays || habit.daysOfWeek & 127 != 0 else { return (0, 0) }

        var currentStreak = 0
        var d = checkDay
        while true {
            if isScheduledOn(habit, dayEpoch: d) {
                guard completedDays.contains(d) else { break }
                currentStreak += 1
            }
            d -= 1
        }

        // From one check-off to the next: the streak goes on when no day in between was missed.
        var bestStreak = 0
        var running = 0
        var last: Int64?
        for day in completedDays.sorted() where isScheduledOn(habit, dayEpoch: day) {
            if let last, day - last <= 7, !((last + 1)..<day).contains(where: { isScheduledOn(habit, dayEpoch: $0) }) {
                running += 1
            } else {
                running = 1
            }
            bestStreak = max(bestStreak, running)
            last = day
        }

        return (currentStreak, max(bestStreak, currentStreak))
    }

    /// Completion rate over the last `windowDays` scheduled days.
    public static func completionRate(
        habit: Habit,
        records: [HabitRecord],
        todayEpoch: Int64 = EpochDay.today(),
        windowDays: Int = 30
    ) -> Double {
        let completedDays = Set(records.filter(\.completed).map(\.dayEpoch))
        var scheduledCount = 0
        var completedCount = 0
        for i in 0..<windowDays {
            let d = todayEpoch - Int64(i)
            if isScheduledOn(habit, dayEpoch: d) {
                scheduledCount += 1
                if completedDays.contains(d) { completedCount += 1 }
            }
        }
        return scheduledCount > 0 ? Double(completedCount) / Double(scheduledCount) : 0.0
    }
}

public struct HabitProgress: Identifiable, Equatable, Sendable {
    public var id: String { habit.id }
    public let habit: Habit
    public let record: HabitRecord?
    public let isScheduled: Bool
    public let currentStreak: Int
    public let bestStreak: Int
    public let completionRate30Days: Double

    public init(
        habit: Habit,
        record: HabitRecord?,
        isScheduled: Bool,
        currentStreak: Int,
        bestStreak: Int,
        completionRate30Days: Double
    ) {
        self.habit = habit
        self.record = record
        self.isScheduled = isScheduled
        self.currentStreak = currentStreak
        self.bestStreak = bestStreak
        self.completionRate30Days = completionRate30Days
    }

    public var isCompleted: Bool { record?.completed == true }
    public var currentValue: Double { record?.value ?? 0.0 }
    public var progressFraction: Double {
        if habit.targetValue > 0 {
            return min(max(currentValue / habit.targetValue, 0.0), 1.0)
        }
        return isCompleted ? 1.0 : 0.0
    }
}
