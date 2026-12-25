import Foundation

public struct JournalDatabasePayload: Codable, Sendable {
    public var hasInitialized: Bool
    public var notebooks: [JournalNotebook]
    public var entries: [JournalEntry]
    public var habits: [Habit]
    public var habitRecords: [HabitRecord]
    public var templates: [JournalTemplate]
    public var activeNotebookId: String?

    public init(
        hasInitialized: Bool = true,
        notebooks: [JournalNotebook] = [],
        entries: [JournalEntry] = [],
        habits: [Habit] = [],
        habitRecords: [HabitRecord] = [],
        templates: [JournalTemplate] = [],
        activeNotebookId: String? = nil
    ) {
        self.hasInitialized = hasInitialized
        self.notebooks = notebooks
        self.entries = entries
        self.habits = habits
        self.habitRecords = habitRecords
        self.templates = templates
        self.activeNotebookId = activeNotebookId
    }

    enum CodingKeys: String, CodingKey {
        case hasInitialized, notebooks, entries, habits, habitRecords, templates, activeNotebookId
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        hasInitialized = try c.decodeIfPresent(Bool.self, forKey: .hasInitialized) ?? true
        notebooks = try c.decodeIfPresent([JournalNotebook].self, forKey: .notebooks) ?? []
        entries = try c.decodeIfPresent([JournalEntry].self, forKey: .entries) ?? []
        habits = try c.decodeIfPresent([Habit].self, forKey: .habits) ?? []
        habitRecords = try c.decodeIfPresent([HabitRecord].self, forKey: .habitRecords) ?? []
        templates = try c.decodeIfPresent([JournalTemplate].self, forKey: .templates) ?? []
        activeNotebookId = try c.decodeIfPresent(String.self, forKey: .activeNotebookId)
    }
}

public enum ImportMode: String, Codable, CaseIterable, Sendable {
    case merge = "MERGE"
    case replace = "REPLACE"

    public var label: String {
        switch self {
        case .merge: return "Merge (keep existing, newer wins)"
        case .replace: return "Replace everything"
        }
    }
}

public struct ImportReport: Equatable, Sendable {
    public var added: Int = 0
    public var updated: Int = 0
    public var skipped: Int = 0
    public var media: Int = 0
    public var habitsImported: Int = 0

    public init(added: Int = 0, updated: Int = 0, skipped: Int = 0, media: Int = 0, habitsImported: Int = 0) {
        self.added = added
        self.updated = updated
        self.skipped = skipped
        self.media = media
        self.habitsImported = habitsImported
    }

    public var summary: String {
        var parts: [String] = []
        if added > 0 { parts.append("\(added) added") }
        if updated > 0 { parts.append("\(updated) updated") }
        if skipped > 0 { parts.append("\(skipped) unchanged") }
        if habitsImported > 0 { parts.append("\(habitsImported) habits") }
        if media > 0 { parts.append("\(media) media") }
        return parts.isEmpty ? "Nothing new to import." : parts.joined(separator: ", ")
    }
}

/// Thread-safe persistence layer with full CRUD, media directory, settings, journal-linked habit sync,
/// 30-day trash purge, and Android-compatible ZIP/JSON/Markdown/Text export & import.
public final class JournalRepository: @unchecked Sendable {
    public let baseDirectory: URL
    public let mediaDirectory: URL
    private let dbFile: URL
    private let settingsFile: URL
    private let backupSettingsFile: URL
    private let lock = NSLock()

    public private(set) var notebooks: [JournalNotebook] = []
    public private(set) var entries: [JournalEntry] = []
    public private(set) var habits: [Habit] = []
    public private(set) var habitRecords: [HabitRecord] = []
    public private(set) var templates: [JournalTemplate] = []
    public private(set) var activeNotebookId: String? = nil
    public private(set) var appSettings: AppSettings = AppSettings()
    public private(set) var backupSettings: BackupSettings = BackupSettings()

    public init(baseDirectory: URL) {
        self.baseDirectory = baseDirectory
        self.mediaDirectory = baseDirectory.appendingPathComponent("media", isDirectory: true)
        self.dbFile = baseDirectory.appendingPathComponent("journal.json")
        self.settingsFile = baseDirectory.appendingPathComponent("settings.json")
        self.backupSettingsFile = baseDirectory.appendingPathComponent("backup_settings.json")
        try? FileManager.default.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: mediaDirectory, withIntermediateDirectories: true)
        load()
        purgeExpiredTrash()
    }

    public static func defaultLocation() -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent("Journal", isDirectory: true)
    }

    public func mediaURL(for fileName: String) -> URL {
        mediaDirectory.appendingPathComponent(fileName)
    }

    public func load() {
        lock.lock()
        defer { lock.unlock() }

        let decoder = JSONDecoder()

        if let sData = try? Data(contentsOf: settingsFile),
           let decoded = try? decoder.decode(AppSettings.self, from: sData) {
            self.appSettings = decoded
        }

        if let bData = try? Data(contentsOf: backupSettingsFile),
           let decoded = try? decoder.decode(BackupSettings.self, from: bData) {
            self.backupSettings = decoded
        }

        guard let data = try? Data(contentsOf: dbFile) else {
            seedDefaults()
            saveLocked()
            return
        }

        if let payload = try? decoder.decode(JournalDatabasePayload.self, from: data) {
            // Never re-seed demo entries or habits if the user intentionally emptied their journal!
            self.notebooks = payload.notebooks.isEmpty ? Self.defaultNotebooks() : payload.notebooks
            self.entries = payload.entries
            self.habits = payload.habits
            self.habitRecords = payload.habitRecords
            self.templates = payload.templates
            self.activeNotebookId = payload.activeNotebookId
        } else {
            seedDefaults()
            saveLocked()
        }
    }

    private func seedDefaults() {
        self.notebooks = Self.defaultNotebooks()
        self.activeNotebookId = nil // "All" notebooks view by default
        self.habits = []
        self.habitRecords = []
        self.templates = []
        self.entries = []
    }

    public static func defaultNotebooks() -> [JournalNotebook] {
        [
            JournalNotebook(id: "personal", name: "Personal", color: JournalPalettes.journalColors[0], sortOrder: 0),
        ]
    }

    /// All available templates: user custom templates followed by Android's 9 built-in templates.
    public var allTemplates: [JournalTemplate] {
        lock.lock()
        let custom = templates
        lock.unlock()
        return custom + Templates.builtIn
    }

    public func save() {
        lock.lock()
        defer { lock.unlock() }
        saveLocked()
    }

    private func saveLocked() {
        let payload = JournalDatabasePayload(
            hasInitialized: true,
            notebooks: notebooks,
            entries: entries,
            habits: habits,
            habitRecords: habitRecords,
            templates: templates,
            activeNotebookId: activeNotebookId
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(payload) {
            try? data.write(to: dbFile, options: .atomic)
        }
    }

    public func updateSettings(_ transform: (inout AppSettings) -> Void) {
        lock.lock()
        transform(&appSettings)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(appSettings) {
            try? data.write(to: settingsFile, options: .atomic)
        }
        lock.unlock()
    }

    public func updateBackupSettings(_ transform: (inout BackupSettings) -> Void) {
        lock.lock()
        transform(&backupSettings)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(backupSettings) {
            try? data.write(to: backupSettingsFile, options: .atomic)
        }
        lock.unlock()
    }

    // MARK: - Entries CRUD & Journal-Linked Habit Sync

    /// Saves an entry, recalculating local `dayEpoch`, `hour`, `wordCount`, and `updatedAt`,
    /// then syncs any journal-linked habits for the affected day(s).
    /// Returns any habits that newly completed for `today`.
    @discardableResult
    public func saveEntry(_ entry: JournalEntry, todayEpoch: Int64 = EpochDay.today()) -> [Habit] {
        lock.lock()
        var e = entry
        e.dayEpoch = EpochDay.from(millis: e.createdAt, zoneId: e.zoneId)
        e.hour = EpochDay.hour(forMillis: e.createdAt, zoneId: e.zoneId)
        e.wordCount = JournalEntry.calculateWordCount(title: e.title, body: e.body)
        e.updatedAt = Int64(Date().timeIntervalSince1970 * 1000)

        var affectedDays: Set<Int64> = [e.dayEpoch]
        if let idx = entries.firstIndex(where: { $0.id == e.id }) {
            affectedDays.insert(entries[idx].dayEpoch)
            entries[idx] = e
        } else {
            entries.append(e)
        }
        let completedToday = syncJournalLinkedHabitsLocked(days: affectedDays, today: todayEpoch)
        saveLocked()
        lock.unlock()
        return completedToday
    }

    public func entry(id: String) -> JournalEntry? {
        lock.lock()
        defer { lock.unlock() }
        return entries.first { $0.id == id }
    }

    @discardableResult
    public func toggleTask(entryId: String, line: Int, todayEpoch: Int64 = EpochDay.today()) -> [Habit] {
        lock.lock()
        guard let idx = entries.firstIndex(where: { $0.id == entryId }) else {
            lock.unlock()
            return []
        }
        let updatedBody = Md.toggleTask(entries[idx].body, line: line)
        guard updatedBody != entries[idx].body else {
            lock.unlock()
            return []
        }
        entries[idx].body = updatedBody
        entries[idx].wordCount = JournalEntry.calculateWordCount(title: entries[idx].title, body: updatedBody)
        entries[idx].updatedAt = Int64(Date().timeIntervalSince1970 * 1000)
        let day = entries[idx].dayEpoch
        let completed = syncJournalLinkedHabitsLocked(days: [day], today: todayEpoch)
        saveLocked()
        lock.unlock()
        return completed
    }

    public func toggleStar(entryId: String) {
        lock.lock()
        if let idx = entries.firstIndex(where: { $0.id == entryId }) {
            entries[idx].starred.toggle()
            entries[idx].updatedAt = Int64(Date().timeIntervalSince1970 * 1000)
            saveLocked()
        }
        lock.unlock()
    }

    public func moveEntries(ids: [String], toJournalId: String) {
        lock.lock()
        let idSet = Set(ids)
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        for i in entries.indices where idSet.contains(entries[i].id) {
            entries[i].journalId = toJournalId
            entries[i].updatedAt = now
        }
        saveLocked()
        lock.unlock()
    }

    @discardableResult
    public func duplicateEntry(id: String) -> JournalEntry? {
        lock.lock()
        defer { lock.unlock() }
        guard let orig = entries.first(where: { $0.id == id }) else { return nil }
        let newId = UUID().uuidString
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let copiedAttachments = orig.attachments.map { att in
            var copy = att
            copy.id = UUID().uuidString
            copy.entryId = newId
            return copy
        }
        let dup = JournalEntry(
            id: newId,
            journalId: orig.journalId,
            title: orig.title.isEmpty ? "" : "\(orig.title) (copy)",
            body: orig.body,
            createdAt: now,
            zoneId: TimeZone.current.identifier,
            mood: orig.mood,
            starred: false,
            placeName: orig.placeName,
            latitude: orig.latitude,
            longitude: orig.longitude,
            weather: orig.weather,
            tags: orig.tags,
            people: orig.people,
            attachments: copiedAttachments,
            deletedAt: nil
        )
        entries.append(dup)
        _ = syncJournalLinkedHabitsLocked(days: [dup.dayEpoch], today: EpochDay.today())
        saveLocked()
        return dup
    }

    public func deleteEntry(id: String, todayEpoch: Int64 = EpochDay.today()) {
        trashEntries(ids: [id], todayEpoch: todayEpoch)
    }

    public func trashEntries(ids: [String], todayEpoch: Int64 = EpochDay.today()) {
        lock.lock()
        let idSet = Set(ids)
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        var affectedDays = Set<Int64>()
        for i in entries.indices where idSet.contains(entries[i].id) {
            entries[i].deletedAt = now
            entries[i].updatedAt = now
            affectedDays.insert(entries[i].dayEpoch)
        }
        _ = syncJournalLinkedHabitsLocked(days: affectedDays, today: todayEpoch)
        saveLocked()
        lock.unlock()
    }

    public func restoreEntries(ids: [String], todayEpoch: Int64 = EpochDay.today()) {
        lock.lock()
        let idSet = Set(ids)
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        var affectedDays = Set<Int64>()
        for i in entries.indices where idSet.contains(entries[i].id) {
            entries[i].deletedAt = nil
            entries[i].updatedAt = now
            affectedDays.insert(entries[i].dayEpoch)
        }
        _ = syncJournalLinkedHabitsLocked(days: affectedDays, today: todayEpoch)
        saveLocked()
        lock.unlock()
    }

    public func permanentlyDeleteEntry(id: String) {
        permanentlyDeleteEntries(ids: [id])
    }

    public func permanentlyDeleteEntries(ids: [String]) {
        lock.lock()
        let idSet = Set(ids)
        let removedEntries = entries.filter { idSet.contains($0.id) }
        entries.removeAll { idSet.contains($0.id) }
        let remainingFiles = Set(entries.flatMap { $0.attachments.map(\.fileName) })
        for e in removedEntries {
            for att in e.attachments where !remainingFiles.contains(att.fileName) {
                try? FileManager.default.removeItem(at: mediaURL(for: att.fileName))
            }
        }
        saveLocked()
        lock.unlock()
    }

    public func emptyTrash() {
        lock.lock()
        let trashedIds = entries.filter { $0.deletedAt != nil }.map(\.id)
        lock.unlock()
        permanentlyDeleteEntries(ids: trashedIds)
    }

    /// Removes entries trashed more than 30 days ago.
    public func purgeExpiredTrash(nowMillis: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) {
        let thirtyDaysMs: Int64 = 30 * 86_400 * 1000
        lock.lock()
        let expiredIds = entries.compactMap { e -> String? in
            guard let deleted = e.deletedAt, nowMillis - deleted >= thirtyDaysMs else { return nil }
            return e.id
        }
        lock.unlock()
        if !expiredIds.isEmpty {
            permanentlyDeleteEntries(ids: expiredIds)
        }
    }

    public func onThisDayEntries(todayEpoch: Int64 = EpochDay.today()) -> [JournalEntry] {
        let (todayYear, todayMonth, todayDay) = EpochDay.components(for: todayEpoch)
        lock.lock()
        let matches = entries.filter { e in
            guard e.deletedAt == nil else { return false }
            let (y, m, d) = EpochDay.components(for: e.dayEpoch)
            return y < todayYear && m == todayMonth && d == todayDay
        }.sorted { $0.dayEpoch > $1.dayEpoch }
        lock.unlock()
        return matches
    }

    // MARK: - Media Files

    public func saveMedia(data: Data, fileExtension: String) throws -> String {
        let fileName = "\(UUID().uuidString.lowercased()).\(fileExtension)"
        let url = mediaURL(for: fileName)
        try FileManager.default.createDirectory(at: mediaDirectory, withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
        return fileName
    }

    public func deleteMedia(fileName: String) {
        lock.lock()
        let stillReferenced = entries.contains { $0.attachments.contains { $0.fileName == fileName } }
        lock.unlock()
        if !stillReferenced {
            try? FileManager.default.removeItem(at: mediaURL(for: fileName))
        }
    }

    // MARK: - Notebooks CRUD

    public func saveNotebook(_ notebook: JournalNotebook) {
        lock.lock()
        if let idx = notebooks.firstIndex(where: { $0.id == notebook.id }) {
            notebooks[idx] = notebook
        } else {
            var nb = notebook
            nb.sortOrder = (notebooks.map(\.sortOrder).max() ?? -1) + 1
            notebooks.append(nb)
        }
        saveLocked()
        lock.unlock()
    }

    /// Deletes a notebook, moving its entries to the first remaining notebook (cannot delete the last notebook).
    public func deleteNotebook(id: String) {
        lock.lock()
        guard notebooks.count > 1, let fallback = notebooks.first(where: { $0.id != id }) else {
            lock.unlock()
            return
        }
        for i in entries.indices where entries[i].journalId == id {
            entries[i].journalId = fallback.id
        }
        notebooks.removeAll { $0.id == id }
        if activeNotebookId == id { activeNotebookId = nil }
        saveLocked()
        lock.unlock()
    }

    public func setActiveNotebook(id: String?) {
        lock.lock()
        activeNotebookId = id
        saveLocked()
        lock.unlock()
    }

    // MARK: - Tags & People Management

    public func renameTag(from oldTag: String, to newRaw: String) {
        let target = TagNames.normalize(newRaw)
        guard !target.isEmpty, target != oldTag else { return }
        lock.lock()
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        for i in entries.indices where entries[i].tags.contains(oldTag) {
            var updated = entries[i].tags.map { $0 == oldTag ? target : $0 }
            var seen = Set<String>()
            updated = updated.filter { seen.insert($0).inserted }
            entries[i].tags = updated
            entries[i].updatedAt = now
        }
        saveLocked()
        lock.unlock()
    }

    public func deleteTag(_ tag: String) {
        lock.lock()
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        for i in entries.indices where entries[i].tags.contains(tag) {
            entries[i].tags.removeAll { $0 == tag }
            entries[i].updatedAt = now
        }
        saveLocked()
        lock.unlock()
    }

    public func renamePerson(from oldPerson: String, to newRaw: String) {
        let target = newRaw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty, target != oldPerson else { return }
        lock.lock()
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        for i in entries.indices where entries[i].people.contains(oldPerson) {
            var updated = entries[i].people.map { $0 == oldPerson ? target : $0 }
            var seen = Set<String>()
            updated = updated.filter { seen.insert($0.lowercased()).inserted }
            entries[i].people = updated
            entries[i].updatedAt = now
        }
        saveLocked()
        lock.unlock()
    }

    public func deletePerson(_ person: String) {
        lock.lock()
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        for i in entries.indices where entries[i].people.contains(person) {
            entries[i].people.removeAll { $0 == person }
            entries[i].updatedAt = now
        }
        saveLocked()
        lock.unlock()
    }

    // MARK: - Templates CRUD

    public func saveTemplate(_ template: JournalTemplate) {
        lock.lock()
        var t = template
        t.builtIn = false
        if let idx = templates.firstIndex(where: { $0.id == t.id }) {
            templates[idx] = t
        } else {
            t.sortOrder = (templates.map(\.sortOrder).max() ?? -1) + 1
            templates.append(t)
        }
        saveLocked()
        lock.unlock()
    }

    public func deleteTemplate(id: String) {
        lock.lock()
        templates.removeAll { $0.id == id }
        saveLocked()
        lock.unlock()
    }

    // MARK: - Habits CRUD & Progress

    public func saveHabit(_ habit: Habit, todayEpoch: Int64 = EpochDay.today()) {
        lock.lock()
        if let idx = habits.firstIndex(where: { $0.id == habit.id }) {
            habits[idx] = habit
        } else {
            var h = habit
            h.sortOrder = (habits.map(\.sortOrder).max() ?? -1) + 1
            habits.append(h)
        }
        if habit.journalLinked && !habit.archived {
            // Backfill today from existing journaling when linking a habit
            _ = syncJournalLinkedHabitsLocked(days: [todayEpoch], today: todayEpoch)
        }
        saveLocked()
        lock.unlock()
    }

    public func archiveHabit(id: String, archived: Bool) {
        lock.lock()
        if let idx = habits.firstIndex(where: { $0.id == id }) {
            habits[idx].archived = archived
            saveLocked()
        }
        lock.unlock()
    }

    public func deleteHabit(id: String) {
        lock.lock()
        habits.removeAll { $0.id == id }
        habitRecords.removeAll { $0.habitId == id }
        saveLocked()
        lock.unlock()
    }

    public func toggleHabit(habitId: String, dayEpoch: Int64) {
        lock.lock()
        guard let habit = habits.first(where: { $0.id == habitId }) else {
            lock.unlock()
            return
        }
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        if let idx = habitRecords.firstIndex(where: { $0.habitId == habitId && $0.dayEpoch == dayEpoch }),
           habitRecords[idx].completed {
            if habit.type == .yesNo {
                if habitRecords[idx].notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    habitRecords.remove(at: idx)
                } else {
                    habitRecords[idx].value = 0
                    habitRecords[idx].completed = false
                    habitRecords[idx].updatedAt = now
                }
            } else {
                habitRecords[idx].value = 0
                habitRecords[idx].completed = false
                habitRecords[idx].updatedAt = now
            }
        } else {
            let target = max(habit.targetValue, 1.0)
            if let idx = habitRecords.firstIndex(where: { $0.habitId == habitId && $0.dayEpoch == dayEpoch }) {
                habitRecords[idx].value = target
                habitRecords[idx].completed = true
                habitRecords[idx].updatedAt = now
            } else {
                habitRecords.append(HabitRecord(habitId: habitId, dayEpoch: dayEpoch, value: target, completed: true, notes: "", updatedAt: now))
            }
        }
        saveLocked()
        lock.unlock()
    }

    public func incrementHabit(habitId: String, dayEpoch: Int64, delta: Double) {
        lock.lock()
        guard let habit = habits.first(where: { $0.id == habitId }) else {
            lock.unlock()
            return
        }
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let idx = habitRecords.firstIndex(where: { $0.habitId == habitId && $0.dayEpoch == dayEpoch })
        let current = idx != nil ? habitRecords[idx!].value : 0.0
        let newVal = max(0.0, current + delta)
        let target = max(habit.targetValue, 1.0)
        let completed = newVal >= target

        if let idx = idx {
            if newVal == 0 && habitRecords[idx].notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                habitRecords.remove(at: idx)
            } else {
                habitRecords[idx].value = newVal
                habitRecords[idx].completed = completed
                habitRecords[idx].updatedAt = now
            }
        } else if newVal > 0 {
            habitRecords.append(HabitRecord(habitId: habitId, dayEpoch: dayEpoch, value: newVal, completed: completed, notes: "", updatedAt: now))
        }
        saveLocked()
        lock.unlock()
    }

    public func setHabitValue(habitId: String, dayEpoch: Int64, value: Double, notes: String) {
        lock.lock()
        guard let habit = habits.first(where: { $0.id == habitId }) else {
            lock.unlock()
            return
        }
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let clamped = max(0.0, value)
        let target = max(habit.targetValue, 1.0)
        let completed = habit.type == .yesNo ? (clamped >= 1.0) : (clamped >= target)
        let cleanNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)

        if let idx = habitRecords.firstIndex(where: { $0.habitId == habitId && $0.dayEpoch == dayEpoch }) {
            if clamped == 0 && cleanNotes.isEmpty {
                habitRecords.remove(at: idx)
            } else {
                habitRecords[idx].value = clamped
                habitRecords[idx].completed = completed
                habitRecords[idx].notes = cleanNotes
                habitRecords[idx].updatedAt = now
            }
        } else if clamped > 0 || !cleanNotes.isEmpty {
            habitRecords.append(HabitRecord(habitId: habitId, dayEpoch: dayEpoch, value: clamped, completed: completed, notes: cleanNotes, updatedAt: now))
        }
        saveLocked()
        lock.unlock()
    }

    public func habitProgress(forDay dayEpoch: Int64, todayEpoch: Int64 = EpochDay.today(), includeArchived: Bool = false) -> [HabitProgress] {
        lock.lock()
        let targetHabits = habits.filter { includeArchived || !$0.archived }.sorted { $0.sortOrder < $1.sortOrder }
        let recordsByHabit = Dictionary(grouping: habitRecords, by: \.habitId)
        lock.unlock()

        return targetHabits.map { habit in
            let allRecs = recordsByHabit[habit.id] ?? []
            let dayRec = allRecs.first { $0.dayEpoch == dayEpoch }
            let isScheduled = JournalHabit.isScheduledOn(habit, dayEpoch: dayEpoch)
            let (cur, best) = JournalHabit.calculateStreaks(habit: habit, records: allRecs, todayEpoch: todayEpoch)
            let rate = JournalHabit.completionRate(habit: habit, records: allRecs, todayEpoch: todayEpoch, windowDays: 30)
            return HabitProgress(
                habit: habit,
                record: dayRec,
                isScheduled: isScheduled,
                currentStreak: cur,
                bestStreak: best,
                completionRate30Days: rate
            )
        }
    }

    private func syncJournalLinkedHabitsLocked(days: Set<Int64>, today: Int64) -> [Habit] {
        let linked = habits.filter { $0.journalLinked && !$0.archived }
        guard !linked.isEmpty else { return [] }

        var newlyCompletedToday: [Habit] = []
        let now = Int64(Date().timeIntervalSince1970 * 1000)

        for day in days {
            let dayEntries = entries.filter { $0.deletedAt == nil && $0.dayEpoch == day && $0.hasContent }
            let totalWords = dayEntries.reduce(0) { $0 + $1.wordCount }
            let summary = JournalDay(entries: dayEntries.count, words: totalWords)
            let mayLower = day >= today

            for habit in linked {
                let existingIdx = habitRecords.firstIndex(where: { $0.habitId == habit.id && $0.dayEpoch == day })
                let existing = existingIdx != nil ? habitRecords[existingIdx!] : nil
                let action = JournalHabit.plan(habit: habit, existing: existing, day: summary, mayLower: mayLower)

                switch action {
                case .keep:
                    break
                case .remove:
                    if let idx = existingIdx { habitRecords.remove(at: idx) }
                case .write(let value, let completed):
                    let wasCompleted = existing?.completed == true
                    if let idx = existingIdx {
                        habitRecords[idx].value = value
                        habitRecords[idx].completed = completed
                        habitRecords[idx].updatedAt = now
                    } else {
                        habitRecords.append(HabitRecord(habitId: habit.id, dayEpoch: day, value: value, completed: completed, notes: "", updatedAt: now))
                    }
                    if completed && !wasCompleted && day == today {
                        newlyCompletedToday.append(habit)
                    }
                }
            }
        }
        return newlyCompletedToday
    }

    // MARK: - Archive Export & Import (Android-compatible ZIP Layout)

    public func exportZipArchive(includeMedia: Bool = true, appVersion: String = "1.1.4") throws -> Data {
        lock.lock()
        let snapNotebooks = notebooks
        let snapEntries = entries
        let snapHabits = habits
        let snapRecords = habitRecords
        let snapTemplates = templates
        let snapSettings = appSettings
        lock.unlock()

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]

        var zipEntries: [ZipArchive.Entry] = []

        // journals.json
        let journalsData = try encoder.encode(snapNotebooks.map {
            ArchiveJournalDto(id: $0.id, name: $0.name, color: Int($0.color), sortOrder: $0.sortOrder, createdAt: $0.createdAt)
        })
        zipEntries.append(ZipArchive.Entry(path: "journals.json", data: journalsData))

        // templates.json
        let templatesData = try encoder.encode(snapTemplates.map {
            ArchiveTemplateDto(id: $0.id, name: $0.name, title: $0.title, body: $0.body, tags: $0.tags.joined(separator: ","), sortOrder: $0.sortOrder)
        })
        zipEntries.append(ZipArchive.Entry(path: "templates.json", data: templatesData))

        // habits.json
        let habitsData = try encoder.encode(snapHabits.map {
            ArchiveHabitDto(
                id: $0.id, name: $0.name, description: $0.description, color: Int($0.color),
                icon: $0.icon, type: $0.type.rawValue, targetValue: $0.targetValue, unit: $0.unit,
                frequencyType: $0.frequencyType.rawValue, daysOfWeek: $0.daysOfWeek,
                targetDaysPerWeek: $0.targetDaysPerWeek, reminderTime: $0.reminderTime,
                archived: $0.archived, sortOrder: $0.sortOrder, createdAt: $0.createdAt,
                journalLinked: $0.journalLinked
            )
        })
        zipEntries.append(ZipArchive.Entry(path: "habits.json", data: habitsData))

        // habit_records.json
        let recordsData = try encoder.encode(snapRecords.map {
            ArchiveHabitRecordDto(habitId: $0.habitId, dayEpoch: $0.dayEpoch, value: $0.value, completed: $0.completed, notes: $0.notes, updatedAt: $0.updatedAt)
        })
        zipEntries.append(ZipArchive.Entry(path: "habit_records.json", data: recordsData))

        // settings.json
        if let settingsData = try? encoder.encode(snapSettings) {
            zipEntries.append(ZipArchive.Entry(path: "settings.json", data: settingsData))
        }

        // entries.jsonl
        var jsonl = Data()
        var mediaFiles = Set<String>()
        for e in snapEntries {
            let dto = ArchiveEntryDto(
                id: e.id, journalId: e.journalId, title: e.title, body: e.body,
                createdAt: e.createdAt, zoneId: e.zoneId, updatedAt: e.updatedAt,
                mood: e.mood.rawValue, starred: e.starred, placeName: e.placeName,
                latitude: e.latitude, longitude: e.longitude, weather: e.weather,
                deletedAt: e.deletedAt, tags: e.tags, people: e.people,
                attachments: e.attachments.map {
                    ArchiveAttachmentDto(
                        id: $0.id, kind: $0.kind.rawValue, fileName: $0.fileName, mime: $0.mime,
                        sizeBytes: $0.sizeBytes, durationMs: $0.durationMs, width: $0.width,
                        height: $0.height, caption: $0.caption, sortOrder: $0.sortOrder, createdAt: $0.createdAt
                    )
                }
            )
            let line = try encoder.encode(dto)
            jsonl.append(line)
            jsonl.append(0x0A)
            if includeMedia {
                for a in e.attachments { mediaFiles.insert(a.fileName) }
            }
        }
        zipEntries.append(ZipArchive.Entry(path: "entries.jsonl", data: jsonl))

        // media/<file>
        var mediaCount = 0
        if includeMedia {
            for fileName in mediaFiles.sorted() {
                if let fileData = try? Data(contentsOf: mediaURL(for: fileName)) {
                    zipEntries.append(ZipArchive.Entry(path: "media/\(fileName)", data: fileData))
                    mediaCount += 1
                }
            }
        }

        // manifest.json
        let manifest = ArchiveManifestDto(
            format: 1,
            app: "Journal",
            createdAt: Int64(Date().timeIntervalSince1970 * 1000),
            appVersion: appVersion,
            entryCount: snapEntries.count,
            mediaCount: mediaCount,
            includesMedia: includeMedia
        )
        zipEntries.insert(ZipArchive.Entry(path: "manifest.json", data: try encoder.encode(manifest)), at: 0)

        return ZipArchive.create(entries: zipEntries)
    }

    public func importArchiveData(_ rawData: Data, passphrase: String? = nil, mode: ImportMode = .merge) throws -> ImportReport {
        let plainData: Data
        if BackupCrypto.isEncrypted(rawData) {
            guard let pass = passphrase, !pass.isEmpty else {
                throw BackupCryptoError.wrongPassphrase
            }
            plainData = try BackupCrypto.decrypt(rawData, passphrase: pass)
        } else {
            plainData = rawData
        }

        // Check if ZIP archive (starts with PK\x03\x04) or raw JSON payload
        if plainData.count >= 4,
           plainData[0] == 0x50, plainData[1] == 0x4B {
            let files = try ZipArchive.read(plainData)
            return try importZipFiles(files, mode: mode)
        }

        // Try direct JournalDatabasePayload JSON
        let decoder = JSONDecoder()
        if let payload = try? decoder.decode(JournalDatabasePayload.self, from: plainData) {
            return applyPayloadImport(
                notebooks: payload.notebooks,
                entries: payload.entries,
                habits: payload.habits,
                records: payload.habitRecords,
                templates: payload.templates,
                mediaFiles: [:],
                mode: mode
            )
        }

        throw ZipArchive.ZipError.invalidArchive("Unsupported backup file format.")
    }

    private func importZipFiles(_ files: [String: Data], mode: ImportMode) throws -> ImportReport {
        let decoder = JSONDecoder()

        var importedNotebooks: [JournalNotebook] = []
        if let jData = files["journals.json"], let dtos = try? decoder.decode([ArchiveJournalDto].self, from: jData) {
            importedNotebooks = dtos.map {
                JournalNotebook(id: $0.id, name: $0.name, color: Int64(UInt32(bitPattern: Int32(truncatingIfNeeded: $0.color))), sortOrder: $0.sortOrder, createdAt: $0.createdAt)
            }
        }

        var importedTemplates: [JournalTemplate] = []
        if let tData = files["templates.json"], let dtos = try? decoder.decode([ArchiveTemplateDto].self, from: tData) {
            importedTemplates = dtos.map {
                JournalTemplate(id: $0.id, name: $0.name, title: $0.title, body: $0.body, tags: TagNames.parse($0.tags), sortOrder: $0.sortOrder, builtIn: false)
            }
        }

        var importedHabits: [Habit] = []
        if let hData = files["habits.json"], let dtos = try? decoder.decode([ArchiveHabitDto].self, from: hData) {
            importedHabits = dtos.map {
                Habit(
                    id: $0.id, name: $0.name, description: $0.description,
                    color: Int64(UInt32(bitPattern: Int32(truncatingIfNeeded: $0.color))),
                    icon: $0.icon, type: HabitType(rawValue: $0.type) ?? .yesNo,
                    targetValue: $0.targetValue, unit: $0.unit,
                    frequencyType: FrequencyType(rawValue: $0.frequencyType) ?? .everyDay,
                    daysOfWeek: $0.daysOfWeek, targetDaysPerWeek: $0.targetDaysPerWeek,
                    reminderTime: $0.reminderTime, archived: $0.archived,
                    sortOrder: $0.sortOrder, createdAt: $0.createdAt,
                    journalLinked: $0.journalLinked
                )
            }
        }

        var importedRecords: [HabitRecord] = []
        if let rData = files["habit_records.json"], let dtos = try? decoder.decode([ArchiveHabitRecordDto].self, from: rData) {
            importedRecords = dtos.map {
                HabitRecord(habitId: $0.habitId, dayEpoch: $0.dayEpoch, value: $0.value, completed: $0.completed, notes: $0.notes, updatedAt: $0.updatedAt)
            }
        }

        var importedEntries: [JournalEntry] = []
        if let eData = files["entries.jsonl"], let text = String(data: eData, encoding: .utf8) {
            for line in text.components(separatedBy: .newlines) where !line.trimmingCharacters(in: .whitespaces).isEmpty {
                if let lineData = line.data(using: .utf8),
                   let dto = try? decoder.decode(ArchiveEntryDto.self, from: lineData) {
                    let zone = dto.zoneId.isEmpty ? TimeZone.current.identifier : dto.zoneId
                    let entry = JournalEntry(
                        id: dto.id,
                        journalId: dto.journalId,
                        title: dto.title,
                        body: dto.body,
                        createdAt: dto.createdAt,
                        zoneId: zone,
                        updatedAt: dto.updatedAt == 0 ? dto.createdAt : dto.updatedAt,
                        mood: Mood.from(level: dto.mood),
                        starred: dto.starred,
                        placeName: dto.placeName,
                        latitude: dto.latitude,
                        longitude: dto.longitude,
                        weather: dto.weather,
                        tags: dto.tags,
                        people: dto.people,
                        attachments: dto.attachments.map {
                            JournalAttachment(
                                id: $0.id, entryId: dto.id, kind: AttachmentKind(rawValue: $0.kind) ?? .photo,
                                fileName: $0.fileName, mime: $0.mime, sizeBytes: $0.sizeBytes,
                                durationMs: $0.durationMs, width: $0.width, height: $0.height,
                                caption: $0.caption, sortOrder: $0.sortOrder, createdAt: $0.createdAt
                            )
                        },
                        deletedAt: dto.deletedAt
                    )
                    importedEntries.append(entry)
                }
            }
        }

        var mediaFiles: [String: Data] = [:]
        for (path, data) in files where path.hasPrefix("media/") {
            let name = String(path.dropFirst("media/".count))
            if !name.isEmpty && !name.contains("/") && !name.contains("..") {
                mediaFiles[name] = data
            }
        }

        return applyPayloadImport(
            notebooks: importedNotebooks,
            entries: importedEntries,
            habits: importedHabits,
            records: importedRecords,
            templates: importedTemplates,
            mediaFiles: mediaFiles,
            mode: mode
        )
    }

    private func applyPayloadImport(
        notebooks importedNotebooks: [JournalNotebook],
        entries importedEntries: [JournalEntry],
        habits importedHabits: [Habit],
        records importedRecords: [HabitRecord],
        templates importedTemplates: [JournalTemplate],
        mediaFiles: [String: Data],
        mode: ImportMode
    ) -> ImportReport {
        lock.lock()
        defer { lock.unlock() }

        var report = ImportReport()

        if mode == .replace {
            self.notebooks = importedNotebooks.isEmpty ? Self.defaultNotebooks() : importedNotebooks
            self.entries = importedEntries
            self.habits = importedHabits
            self.habitRecords = importedRecords
            self.templates = importedTemplates
            report.added = importedEntries.count
            report.habitsImported = importedHabits.count
        } else {
            // Merge notebooks
            for nb in importedNotebooks {
                if !self.notebooks.contains(where: { $0.id == nb.id }) {
                    self.notebooks.append(nb)
                }
            }
            if self.notebooks.isEmpty { self.notebooks = Self.defaultNotebooks() }

            // Merge entries (newer updatedAt wins)
            for e in importedEntries {
                if let idx = self.entries.firstIndex(where: { $0.id == e.id }) {
                    if e.updatedAt > self.entries[idx].updatedAt {
                        self.entries[idx] = e
                        report.updated += 1
                    } else {
                        report.skipped += 1
                    }
                } else {
                    self.entries.append(e)
                    report.added += 1
                }
            }

            // Merge templates
            for t in importedTemplates where !self.templates.contains(where: { $0.id == t.id }) {
                self.templates.append(t)
            }

            // Merge habits
            for h in importedHabits {
                if !self.habits.contains(where: { $0.id == h.id }) {
                    self.habits.append(h)
                    report.habitsImported += 1
                }
            }

            // Merge habit records (newer updatedAt wins)
            for r in importedRecords {
                if let idx = self.habitRecords.firstIndex(where: { $0.habitId == r.habitId && $0.dayEpoch == r.dayEpoch }) {
                    if r.updatedAt > self.habitRecords[idx].updatedAt {
                        self.habitRecords[idx] = r
                    }
                } else {
                    self.habitRecords.append(r)
                }
            }
        }

        // Write media files
        try? FileManager.default.createDirectory(at: mediaDirectory, withIntermediateDirectories: true)
        for (name, data) in mediaFiles {
            let dest = mediaURL(for: name)
            if !FileManager.default.fileExists(atPath: dest.path) {
                if (try? data.write(to: dest, options: .atomic)) != nil {
                    report.media += 1
                }
            }
        }

        saveLocked()
        return report
    }

    // MARK: - Plain Text & Markdown Export / Import

    public func renderPlainText(entry: JournalEntry) -> String {
        var lines: [String] = []
        lines.append(JournalFmt.fullDate(epochDay: entry.dayEpoch) + " · " + JournalFmt.time(entry.createdAt, zoneId: entry.zoneId))
        if !entry.title.isEmpty { lines.append(entry.title) }
        var meta: [String] = []
        if entry.mood != .none { meta.append("Mood: \(entry.mood.label)") }
        if !entry.placeName.isEmpty { meta.append(entry.placeName) }
        if !entry.weather.isEmpty { meta.append(entry.weather) }
        if !meta.isEmpty { lines.append(meta.joined(separator: " · ")) }
        if !entry.body.isEmpty {
            lines.append("")
            lines.append(Md.plain(entry.body))
        }
        if !entry.people.isEmpty {
            lines.append("")
            lines.append("People: " + entry.people.joined(separator: ", "))
        }
        if !entry.tags.isEmpty {
            lines.append("Tags: " + entry.tags.map { "#\($0)" }.joined(separator: " "))
        }
        return lines.joined(separator: "\n")
    }

    public func exportMarkdownBundle() -> String {
        lock.lock()
        let active = entries.filter { $0.deletedAt == nil }.sorted { $0.createdAt > $1.createdAt }
        let nbMap = Dictionary(uniqueKeysWithValues: notebooks.map { ($0.id, $0.name) })
        lock.unlock()

        return active.map { e in
            var header = "---\n"
            header += "date: \(EpochDay.isoString(for: e.dayEpoch))\n"
            header += "journal: \(nbMap[e.journalId] ?? "Personal")\n"
            if e.mood != .none { header += "mood: \(e.mood.label)\n" }
            if !e.people.isEmpty { header += "people: [\(e.people.joined(separator: ", "))]\n" }
            if !e.tags.isEmpty { header += "tags: [\(e.tags.joined(separator: ", "))]\n" }
            if !e.placeName.isEmpty { header += "place: \(e.placeName)\n" }
            if !e.weather.isEmpty { header += "weather: \(e.weather)\n" }
            header += "---\n\n"
            let title = e.title.isEmpty ? "" : "# \(e.title)\n\n"
            return header + title + e.body
        }.joined(separator: "\n\n---\n\n")
    }

    public func exportPlainTextBundle() -> String {
        lock.lock()
        let active = entries.filter { $0.deletedAt == nil }.sorted { $0.createdAt > $1.createdAt }
        lock.unlock()
        return active.map { renderPlainText(entry: $0) }.joined(separator: "\n\n========================================\n\n")
    }

    /// Imports a Markdown or plain-text document as a new journal entry.
    @discardableResult
    public func importMarkdownOrText(fileName: String, content: String) -> ImportReport {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ImportReport(skipped: 1) }

        var title = (fileName as NSString).deletingPathExtension
        var body = trimmed
        let lines = trimmed.components(separatedBy: .newlines)
        if let first = lines.first, first.hasPrefix("# ") {
            title = String(first.dropFirst(2)).trimmingCharacters(in: .whitespaces)
            body = lines.dropFirst().joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let targetNb = notebooks.first?.id ?? "personal"
        let entry = JournalEntry(
            journalId: targetNb,
            title: title,
            body: body,
            tags: Md.hashtags(body)
        )
        saveEntry(entry)
        return ImportReport(added: 1)
    }
}

// MARK: - Archive DTOs (Android Archive.kt Parity)

private struct ArchiveManifestDto: Codable {
    var format: Int = 1
    var app: String = "Journal"
    var createdAt: Int64 = 0
    var appVersion: String = ""
    var entryCount: Int = 0
    var mediaCount: Int = 0
    var includesMedia: Bool = true
}

private struct ArchiveJournalDto: Codable {
    var id: String
    var name: String
    var color: Int = 0
    var sortOrder: Int = 0
    var createdAt: Int64 = 0
}

private struct ArchiveAttachmentDto: Codable {
    var id: String
    var kind: Int = 0
    var fileName: String
    var mime: String = ""
    var sizeBytes: Int64 = 0
    var durationMs: Int64 = 0
    var width: Int = 0
    var height: Int = 0
    var caption: String = ""
    var sortOrder: Int = 0
    var createdAt: Int64 = 0
}

private struct ArchiveEntryDto: Codable {
    var id: String
    var journalId: String
    var title: String = ""
    var body: String = ""
    var createdAt: Int64
    var zoneId: String = ""
    var updatedAt: Int64 = 0
    var mood: Int = 0
    var starred: Bool = false
    var placeName: String = ""
    var latitude: Double? = nil
    var longitude: Double? = nil
    var weather: String = ""
    var deletedAt: Int64? = nil
    var tags: [String] = []
    var people: [String] = []
    var attachments: [ArchiveAttachmentDto] = []
}

private struct ArchiveTemplateDto: Codable {
    var id: String
    var name: String
    var title: String = ""
    var body: String = ""
    var tags: String = ""
    var sortOrder: Int = 0
}

private struct ArchiveHabitDto: Codable {
    var id: String
    var name: String
    var description: String = ""
    var color: Int = 0
    var icon: String = "✓"
    var type: Int = 0
    var targetValue: Double = 1.0
    var unit: String = ""
    var frequencyType: Int = 0
    var daysOfWeek: Int = 127
    var targetDaysPerWeek: Int = 7
    var reminderTime: String? = nil
    var archived: Bool = false
    var sortOrder: Int = 0
    var createdAt: Int64 = 0
    var journalLinked: Bool = false
}

private struct ArchiveHabitRecordDto: Codable {
    var habitId: String
    var dayEpoch: Int64
    var value: Double = 1.0
    var completed: Bool = true
    var notes: String = ""
    var updatedAt: Int64 = 0
}
