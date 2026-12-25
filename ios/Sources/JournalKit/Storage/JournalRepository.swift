import Foundation

public struct JournalDatabasePayload: Codable, Sendable {
    public var notebooks: [JournalNotebook]
    public var entries: [JournalEntry]
    public var habits: [Habit]
    public var habitRecords: [HabitRecord]
    public var templates: [JournalTemplate]
    public var activeNotebookId: String?

    public init(
        notebooks: [JournalNotebook] = [],
        entries: [JournalEntry] = [],
        habits: [Habit] = [],
        habitRecords: [HabitRecord] = [],
        templates: [JournalTemplate] = [],
        activeNotebookId: String? = nil
    ) {
        self.notebooks = notebooks
        self.entries = entries
        self.habits = habits
        self.habitRecords = habitRecords
        self.templates = templates
        self.activeNotebookId = activeNotebookId
    }
}

public final class JournalRepository: @unchecked Sendable {
    public let baseDirectory: URL
    private let dbFile: URL
    private let lock = NSLock()

    public private(set) var notebooks: [JournalNotebook] = []
    public private(set) var entries: [JournalEntry] = []
    public private(set) var habits: [Habit] = []
    public private(set) var habitRecords: [HabitRecord] = []
    public private(set) var templates: [JournalTemplate] = []
    public private(set) var activeNotebookId: String? = nil

    public init(baseDirectory: URL) {
        self.baseDirectory = baseDirectory
        self.dbFile = baseDirectory.appendingPathComponent("journal.json")
        try? FileManager.default.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
        load()
    }

    public static func defaultLocation() -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent("Journal", isDirectory: true)
    }

    public func load() {
        lock.lock()
        defer { lock.unlock() }

        guard let data = try? Data(contentsOf: dbFile) else {
            seedDefaults()
            saveLocked()
            return
        }

        let decoder = JSONDecoder()
        if let payload = try? decoder.decode(JournalDatabasePayload.self, from: data) {
            self.notebooks = payload.notebooks.isEmpty ? Self.defaultNotebooks() : payload.notebooks
            self.entries = payload.entries.isEmpty ? Self.defaultEntries() : payload.entries
            self.habits = payload.habits.isEmpty ? Self.defaultHabits() : payload.habits
            self.habitRecords = payload.habitRecords
            self.templates = payload.templates.isEmpty ? Self.defaultTemplates() : payload.templates
            self.activeNotebookId = payload.activeNotebookId ?? self.notebooks.first?.id
        }
    }

    private func seedDefaults() {
        self.notebooks = Self.defaultNotebooks()
        self.activeNotebookId = self.notebooks.first?.id
        self.habits = Self.defaultHabits()
        self.templates = Self.defaultTemplates()
        self.entries = Self.defaultEntries()
        self.habitRecords = []
    }

    public static func defaultEntries() -> [JournalEntry] {
        let now = Date()
        let day1 = now.addingTimeInterval(-2 * 86400)
        let day2 = now.addingTimeInterval(-1 * 86400)
        let day3 = now

        let e1 = JournalEntry(
            journalId: "personal",
            title: "Morning hike & fresh air",
            body: "Woke up early and headed up the ridge trail. The air was crisp and clear. Feeling grateful for quiet mornings.",
            createdAt: Int64(day1.timeIntervalSince1970 * 1000),
            dayEpoch: Int64(day1.timeIntervalSince1970 / 86400),
            mood: .great,
            starred: true,
            wordCount: 24,
            placeName: "Mountain Ridge",
            tags: ["nature", "gratitude"]
        )
        let e2 = JournalEntry(
            journalId: "work",
            title: "Sprint milestone complete",
            body: "Shipped the new Swift iOS client release ahead of schedule. Great pair programming session today.",
            createdAt: Int64(day2.timeIntervalSince1970 * 1000),
            dayEpoch: Int64(day2.timeIntervalSince1970 / 86400),
            mood: .good,
            starred: false,
            wordCount: 18,
            placeName: "Homelab Office",
            tags: ["development", "milestone"]
        )
        let e3 = JournalEntry(
            journalId: "personal",
            title: "Evening reflections",
            body: "A relaxing evening reading by the fire. Meditated for 15 minutes before winding down.",
            createdAt: Int64(day3.timeIntervalSince1970 * 1000),
            dayEpoch: Int64(day3.timeIntervalSince1970 / 86400),
            mood: .great,
            starred: false,
            wordCount: 16,
            tags: ["mindfulness", "reading"]
        )
        return [e3, e2, e1]
    }

    public static func defaultNotebooks() -> [JournalNotebook] {
        return [
            JournalNotebook(id: "personal", name: "Personal", color: 0xFF3B82C4, sortOrder: 0),
            JournalNotebook(id: "work", name: "Work", color: 0xFFF2A33A, sortOrder: 1),
            JournalNotebook(id: "ideas", name: "Ideas & Dreams", color: 0xFF7C5CC4, sortOrder: 2)
        ]
    }

    public static func defaultHabits() -> [Habit] {
        return [
            Habit(id: "read", name: "Daily Reading", description: "Read 15+ pages", color: 0xFF3B82C4, icon: "book.fill"),
            Habit(id: "exercise", name: "Physical Exercise", description: "Gym, run or walk", color: 0xFFD9453B, icon: "figure.run"),
            Habit(id: "meditation", name: "Mindfulness", description: "10 min meditation", color: 0xFF7C5CC4, icon: "sparkles"),
            Habit(id: "water", name: "Hydration", description: "Drink 8 glasses", color: 0xFF0F9D7A, icon: "drop.fill", type: .numeric, targetValue: 8, unit: "glasses")
        ]
    }

    public static func defaultTemplates() -> [JournalTemplate] {
        return [
            JournalTemplate(
                id: "reflection",
                name: "Daily Reflection",
                title: "Daily Reflection",
                body: "### What went well today?\n- \n\n### What could have gone better?\n- \n\n### Key insight:\n- ",
                tags: ["reflection", "daily"]
            ),
            JournalTemplate(
                id: "gratitude",
                name: "Gratitude Journal",
                title: "3 Things I'm Grateful For",
                body: "1. \n2. \n3. \n\n*Why these matter to me:* ",
                tags: ["gratitude"]
            ),
            JournalTemplate(
                id: "morning",
                name: "Morning Pages",
                title: "Morning Intentions",
                body: "### Top 3 priorities for today:\n1. \n2. \n3. \n\n### Current thoughts & mindset:\n",
                tags: ["morning", "planning"]
            )
        ]
    }

    public func save() {
        lock.lock()
        defer { lock.unlock() }
        saveLocked()
    }

    private func saveLocked() {
        let payload = JournalDatabasePayload(
            notebooks: self.notebooks,
            entries: self.entries,
            habits: self.habits,
            habitRecords: self.habitRecords,
            templates: self.templates,
            activeNotebookId: self.activeNotebookId
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(payload) {
            try? data.write(to: dbFile, options: .atomic)
        }
    }

    // MARK: - Entries

    public func saveEntry(_ entry: JournalEntry) {
        lock.lock()
        defer { lock.unlock() }
        var e = entry
        e.wordCount = JournalEntry.calculateWordCount(e.body)
        if let idx = entries.firstIndex(where: { $0.id == e.id }) {
            entries[idx] = e
        } else {
            entries.append(e)
        }
        saveLocked()
    }

    public func deleteEntry(id: String) {
        lock.lock()
        defer { lock.unlock() }
        if let idx = entries.firstIndex(where: { $0.id == id }) {
            entries[idx].deletedAt = Int64(Date().timeIntervalSince1970 * 1000)
            saveLocked()
        }
    }

    public func permanentlyDeleteEntry(id: String) {
        lock.lock()
        defer { lock.unlock() }
        entries.removeAll { $0.id == id }
        saveLocked()
    }

    // MARK: - Habits

    public func toggleHabit(habitId: String, dayEpoch: Int64) {
        lock.lock()
        defer { lock.unlock() }
        if let idx = habitRecords.firstIndex(where: { $0.habitId == habitId && $0.dayEpoch == dayEpoch }) {
            habitRecords[idx].completed.toggle()
        } else {
            habitRecords.append(HabitRecord(habitId: habitId, dayEpoch: dayEpoch, completed: true))
        }
        saveLocked()
    }

    public func saveHabit(_ habit: Habit) {
        lock.lock()
        defer { lock.unlock() }
        if let idx = habits.firstIndex(where: { $0.id == habit.id }) {
            habits[idx] = habit
        } else {
            habits.append(habit)
        }
        saveLocked()
    }

    public func deleteHabit(id: String) {
        lock.lock()
        defer { lock.unlock() }
        habits.removeAll { $0.id == id }
        habitRecords.removeAll { $0.habitId == id }
        saveLocked()
    }

    public func setActiveNotebook(id: String?) {
        lock.lock()
        defer { lock.unlock() }
        self.activeNotebookId = id
        saveLocked()
    }
}
