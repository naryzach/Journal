import Foundation

public struct Streaks: Equatable, Sendable {
    public let current: Int
    public let longest: Int
    public let writingDays: Int

    public init(current: Int, longest: Int, writingDays: Int) {
        self.current = current
        self.longest = longest
        self.writingDays = writingDays
    }
}

public enum TimeOfDay: String, CaseIterable, Sendable {
    case morning = "Morning"
    case afternoon = "Afternoon"
    case evening = "Evening"
    case night = "Night"

    public static func of(hour: Int) -> TimeOfDay {
        switch hour {
        case 5...11: return .morning
        case 12...16: return .afternoon
        case 17...21: return .evening
        default: return .night
        }
    }
}

public struct MoodPoint: Equatable, Sendable, Identifiable {
    public var id: Int64 { epochDay }
    public let epochDay: Int64
    public let average: Double

    public init(epochDay: Int64, average: Double) {
        self.epochDay = epochDay
        self.average = average
    }
}

public struct JournalStats: Sendable {
    public let totalEntries: Int
    public let totalWords: Int
    public let currentStreakDays: Int
    public let longestStreakDays: Int
    public let writingDays: Int
    public let moodDistribution: [Mood: Int]
    public let topTags: [(tag: String, count: Int)]
    public let topPeople: [(person: String, count: Int)]

    public init(
        totalEntries: Int,
        totalWords: Int,
        currentStreakDays: Int,
        longestStreakDays: Int,
        writingDays: Int = 0,
        moodDistribution: [Mood: Int],
        topTags: [(tag: String, count: Int)],
        topPeople: [(person: String, count: Int)]
    ) {
        self.totalEntries = totalEntries
        self.totalWords = totalWords
        self.currentStreakDays = currentStreakDays
        self.longestStreakDays = longestStreakDays
        self.writingDays = writingDays
        self.moodDistribution = moodDistribution
        self.topTags = topTags
        self.topPeople = topPeople
    }
}

public enum JournalAnalytics {
    public static func streaks(days: Set<Int64>, today: Int64 = EpochDay.today()) -> Streaks {
        guard !days.isEmpty else { return Streaks(current: 0, longest: 0, writingDays: 0) }
        let sorted = days.sorted()
        var longest = 1
        var run = 1
        if sorted.count > 1 {
            for i in 1..<sorted.count {
                run = (sorted[i] == sorted[i - 1] + 1) ? run + 1 : 1
                if run > longest { longest = run }
            }
        }
        var cursor: Int64
        if days.contains(today) {
            cursor = today
        } else if days.contains(today - 1) {
            cursor = today - 1
        } else {
            return Streaks(current: 0, longest: longest, writingDays: days.count)
        }
        var current = 0
        while days.contains(cursor) {
            current += 1
            cursor -= 1
        }
        return Streaks(current: current, longest: longest, writingDays: days.count)
    }

    public static func wordsPerDay(_ entries: [JournalEntry]) -> [Int64: Int] {
        var map: [Int64: Int] = [:]
        for e in entries where e.deletedAt == nil {
            map[e.dayEpoch, default: 0] += e.wordCount
        }
        return map
    }

    /// Entries per weekday, Monday first (index 0 = Monday .. 6 = Sunday).
    public static func byWeekday(_ entries: [JournalEntry]) -> [Int] {
        var counts = Array(repeating: 0, count: 7)
        for e in entries where e.deletedAt == nil {
            let idx = EpochDay.isoWeekday(for: e.dayEpoch) - 1
            if (0..<7).contains(idx) { counts[idx] += 1 }
        }
        return counts
    }

    public static func byTimeOfDay(_ entries: [JournalEntry]) -> [TimeOfDay: Int] {
        var counts: [TimeOfDay: Int] = [:]
        for t in TimeOfDay.allCases { counts[t] = 0 }
        for e in entries where e.deletedAt == nil {
            counts[TimeOfDay.of(hour: e.hour), default: 0] += 1
        }
        return counts
    }

    public static func moodDistribution(_ entries: [JournalEntry]) -> [Int] {
        var counts = Array(repeating: 0, count: 5)
        for e in entries where e.deletedAt == nil && e.mood != .none {
            let idx = e.mood.rawValue - 1
            if (0..<5).contains(idx) { counts[idx] += 1 }
        }
        return counts
    }

    public static func moodSeries(_ entries: [JournalEntry], fromDay: Int64 = Int64.min, toDay: Int64 = Int64.max) -> [MoodPoint] {
        let rated = entries.filter { $0.deletedAt == nil && $0.mood != .none && $0.dayEpoch >= fromDay && $0.dayEpoch <= toDay }
        let grouped = Dictionary(grouping: rated, by: \.dayEpoch)
        return grouped.map { day, list in
            let avg = Double(list.reduce(0) { $0 + $1.mood.rawValue }) / Double(list.count)
            return MoodPoint(epochDay: day, average: avg)
        }.sorted { $0.epochDay < $1.epochDay }
    }

    public static func smooth(_ series: [MoodPoint], window: Int = 5) -> [MoodPoint] {
        let w = max(1, window)
        return series.indices.map { i in
            let from = max(0, i - w + 1)
            let slice = series[from...i]
            let avg = slice.reduce(0.0) { $0 + $1.average } / Double(slice.count)
            return MoodPoint(epochDay: series[i].epochDay, average: avg)
        }
    }

    public static func averageMood(_ entries: [JournalEntry]) -> Double? {
        let rated = entries.filter { $0.deletedAt == nil && $0.mood != .none }
        guard !rated.isEmpty else { return nil }
        return Double(rated.reduce(0) { $0 + $1.mood.rawValue }) / Double(rated.count)
    }

    /// Start epochDay of the heatmap grid covering `weeks` ending with the week of `today`.
    /// `weekStartIso`: 1 = Monday ... 7 = Sunday.
    public static func heatmapStart(today: Int64, weeks: Int, weekStartIso: Int = 1) -> Int64 {
        let todayDow = EpochDay.isoWeekday(for: today)
        let daysBack = (todayDow - weekStartIso + 7) % 7
        return today - Int64(daysBack) - Int64(max(weeks - 1, 0) * 7)
    }

    /// 0..4 shade for a day with `words` written, relative to `typical`.
    public static func heatLevel(words: Int, typical: Int) -> Int {
        if words <= 0 { return 0 }
        if typical <= 0 { return 1 }
        if Double(words) < Double(typical) * 0.5 { return 1 }
        if words < typical { return 2 }
        if words < typical * 2 { return 3 }
        return 4
    }

    /// Median words on days with writing.
    public static func typicalWords(_ perDay: [Int64: Int]) -> Int {
        let vals = perDay.values.filter { $0 > 0 }.sorted()
        guard !vals.isEmpty else { return 0 }
        return vals[vals.count / 2]
    }

    /// Calendar month grid: rows of 7 optional epochDays. `weekStartIso`: 1=Mon..7=Sun.
    public static func monthGrid(year: Int, month: Int, weekStartIso: Int = 1) -> [[Int64?]] {
        let firstEpoch = EpochDay.from(year: year, month: month, day: 1)
        let firstDow = EpochDay.isoWeekday(for: firstEpoch)
        let lead = (firstDow - weekStartIso + 7) % 7
        let length = EpochDay.daysInMonth(year: year, month: month)
        var cells: [Int64?] = Array(repeating: nil, count: lead)
        for d in 0..<length {
            cells.append(firstEpoch + Int64(d))
        }
        while cells.count % 7 != 0 {
            cells.append(nil)
        }
        var rows: [[Int64?]] = []
        for i in stride(from: 0, to: cells.count, by: 7) {
            rows.append(Array(cells[i..<min(i + 7, cells.count)]))
        }
        return rows
    }

    public static func computeStats(entries: [JournalEntry], today: Int64 = EpochDay.today()) -> JournalStats {
        let active = entries.filter { $0.deletedAt == nil }
        let totalWords = active.reduce(0) { $0 + $1.wordCount }
        let days = Set(active.map(\.dayEpoch))
        let s = streaks(days: days, today: today)

        var moods: [Mood: Int] = [:]
        var tagCounts: [String: Int] = [:]
        var peopleCounts: [String: Int] = [:]

        for e in active {
            if e.mood != .none { moods[e.mood, default: 0] += 1 }
            for t in e.tags { tagCounts[t, default: 0] += 1 }
            for p in e.people { peopleCounts[p, default: 0] += 1 }
        }

        let topTags = tagCounts.map { ($0.key, $0.value) }.sorted { $0.1 == $1.1 ? $0.0 < $1.0 : $0.1 > $1.1 }
        let topPeople = peopleCounts.map { ($0.key, $0.value) }.sorted { $0.1 == $1.1 ? $0.0 < $1.0 : $0.1 > $1.1 }

        return JournalStats(
            totalEntries: active.count,
            totalWords: totalWords,
            currentStreakDays: s.current,
            longestStreakDays: s.longest,
            writingDays: s.writingDays,
            moodDistribution: moods,
            topTags: topTags,
            topPeople: topPeople
        )
    }

    public static func habitStreak(habitId: String, records: [HabitRecord], today: Int64 = EpochDay.today()) -> Int {
        let completedDays = Set(records.filter { $0.habitId == habitId && $0.completed }.map(\.dayEpoch))
        return streaks(days: completedDays, today: today).current
    }
}
