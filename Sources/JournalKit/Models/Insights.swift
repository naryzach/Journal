import Foundation

public struct JournalStats: Sendable {
    public let totalEntries: Int
    public let totalWords: Int
    public let currentStreakDays: Int
    public let longestStreakDays: Int
    public let moodDistribution: [Mood: Int]
    public let topTags: [(tag: String, count: Int)]
    public let topPeople: [(person: String, count: Int)]

    public init(
        totalEntries: Int,
        totalWords: Int,
        currentStreakDays: Int,
        longestStreakDays: Int,
        moodDistribution: [Mood: Int],
        topTags: [(tag: String, count: Int)],
        topPeople: [(person: String, count: Int)]
    ) {
        self.totalEntries = totalEntries
        self.totalWords = totalWords
        self.currentStreakDays = currentStreakDays
        self.longestStreakDays = longestStreakDays
        self.moodDistribution = moodDistribution
        self.topTags = topTags
        self.topPeople = topPeople
    }
}

public enum JournalAnalytics {
    public static func computeStats(entries: [JournalEntry]) -> JournalStats {
        let active = entries.filter { $0.deletedAt == nil }
        let totalWords = active.reduce(0) { $0 + $1.wordCount }

        // Day epochs for streaks
        let dayEpochs = Set(active.map { $0.dayEpoch }).sorted()
        let todayEpoch = Int64(Date().timeIntervalSince1970 / 86400)

        var currentStreak = 0
        var checkEpoch = todayEpoch
        // If nothing today, check if wrote yesterday
        if !dayEpochs.contains(checkEpoch) {
            checkEpoch = todayEpoch - 1
        }
        while dayEpochs.contains(checkEpoch) {
            currentStreak += 1
            checkEpoch -= 1
        }

        var longestStreak = 0
        var streak = 0
        var prevEpoch: Int64? = nil
        for e in dayEpochs {
            if let prev = prevEpoch {
                if e == prev + 1 {
                    streak += 1
                } else {
                    streak = 1
                }
            } else {
                streak = 1
            }
            if streak > longestStreak {
                longestStreak = streak
            }
            prevEpoch = e
        }

        // Moods
        var moods: [Mood: Int] = [:]
        for e in active where e.mood != .none {
            moods[e.mood, default: 0] += 1
        }

        // Tags
        var tagCounts: [String: Int] = [:]
        for e in active {
            for t in e.tags {
                tagCounts[t, default: 0] += 1
            }
        }
        let topTags = tagCounts.map { ($0.key, $0.value) }.sorted { $0.1 > $1.1 }

        // People
        var peopleCounts: [String: Int] = [:]
        for e in active {
            for p in e.people {
                peopleCounts[p, default: 0] += 1
            }
        }
        let topPeople = peopleCounts.map { ($0.key, $0.value) }.sorted { $0.1 > $1.1 }

        return JournalStats(
            totalEntries: active.count,
            totalWords: totalWords,
            currentStreakDays: currentStreak,
            longestStreakDays: longestStreak,
            moodDistribution: moods,
            topTags: topTags,
            topPeople: topPeople
        )
    }

    public static func habitStreak(habitId: String, records: [HabitRecord]) -> Int {
        let completedDays = Set(records.filter { $0.habitId == habitId && $0.completed }.map { $0.dayEpoch })
        let todayEpoch = Int64(Date().timeIntervalSince1970 / 86400)

        var streak = 0
        var checkEpoch = todayEpoch
        if !completedDays.contains(checkEpoch) {
            checkEpoch = todayEpoch - 1
        }
        while completedDays.contains(checkEpoch) {
            streak += 1
            checkEpoch -= 1
        }
        return streak
    }
}
