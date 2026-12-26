import Foundation

public struct JournalDatabasePayload: Codable, Sendable {
    public var hasInitialized: Bool
    public var notebooks: [JournalNotebook]
    public var entries: [JournalEntry]
    public var habits: [Habit]
    public var habitRecords: [HabitRecord]
    public var templates: [JournalTemplate]
    public var activeNotebookId: String?
    /// How many things in the file could not be read.
    public private(set) var unreadable = 0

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
        // Every file that this app wrote has a list of entries. Anything else is not a journal.
        let readEntries = try c.decode(Lossy<JournalEntry>.self, forKey: .entries)
        let readNotebooks = try c.decodeIfPresent(Lossy<JournalNotebook>.self, forKey: .notebooks)
        let readHabits = try c.decodeIfPresent(Lossy<Habit>.self, forKey: .habits)
        let readRecords = try c.decodeIfPresent(Lossy<HabitRecord>.self, forKey: .habitRecords)
        let readTemplates = try c.decodeIfPresent(Lossy<JournalTemplate>.self, forKey: .templates)
        hasInitialized = c.value(.hasInitialized, or: true)
        entries = readEntries.elements
        notebooks = readNotebooks?.elements ?? []
        habits = readHabits?.elements ?? []
        habitRecords = readRecords?.elements ?? []
        templates = readTemplates?.elements ?? []
        activeNotebookId = c.optional(.activeNotebookId)
        unreadable = readEntries.skipped + (readNotebooks?.skipped ?? 0) + (readHabits?.skipped ?? 0)
            + (readRecords?.skipped ?? 0) + (readTemplates?.skipped ?? 0)
    }

    public static func decode(_ data: Data) throws -> JournalDatabasePayload {
        try JSONDecoder().decode(JournalDatabasePayload.self, from: data)
    }

    /// Puts right what would trip up the app: things that are there twice, and entries of a journal that is gone.
    mutating func tidy() {
        notebooks = Self.unique(notebooks, by: \.id)
        entries = Self.unique(entries, by: \.id)
        habits = Self.unique(habits, by: \.id)
        habitRecords = Self.unique(habitRecords, by: \.id)
        templates = Self.unique(templates, by: \.id)
        if notebooks.isEmpty { notebooks = JournalRepository.defaultNotebooks() }
        let known = Set(notebooks.map(\.id))
        let first = notebooks.min { $0.sortOrder < $1.sortOrder }?.id ?? notebooks[0].id
        for index in entries.indices {
            if !known.contains(entries[index].journalId) { entries[index].journalId = first }
            if entries[index].attachments.contains(where: { !JournalAttachment.isSafe(fileName: $0.fileName) }) {
                entries[index].attachments.removeAll { !JournalAttachment.isSafe(fileName: $0.fileName) }
            }
        }
        if let active = activeNotebookId, !known.contains(active) { activeNotebookId = nil }
    }

    /// Keeps the last one of those with the same id.
    private static func unique<T>(_ list: [T], by id: (T) -> String) -> [T] {
        var places: [String: Int] = [:]
        var result: [T] = []
        result.reserveCapacity(list.count)
        for item in list {
            if let place = places.updateValue(result.count, forKey: id(item)) {
                places[id(item)] = place
                result[place] = item
            } else {
                result.append(item)
            }
        }
        return result
    }
}

/// Thread-safe persistence layer with full CRUD, media directory, settings, journal-linked habit sync,
/// 30-day trash purge, and Android-compatible ZIP/JSON/Markdown/Text export & import.
public final class JournalRepository: @unchecked Sendable {
    public let baseDirectory: URL
    public let mediaDirectory: URL
    /// The journal itself. Its problems have to be shown, because then something is not saved.
    public let dataFile: DataFile
    private let settingsFile: DataFile
    private let backupSettingsFile: DataFile
    private let lock = NSLock()
    private var store = JournalDatabasePayload()
    private var storedSettings = AppSettings()
    private var storedBackupSettings = BackupSettings()

    public var notebooks: [JournalNotebook] { locked { store.notebooks } }
    public var entries: [JournalEntry] { locked { store.entries } }
    public var habits: [Habit] { locked { store.habits } }
    public var habitRecords: [HabitRecord] { locked { store.habitRecords } }
    public var templates: [JournalTemplate] { locked { store.templates } }
    public var activeNotebookId: String? { locked { store.activeNotebookId } }
    public var appSettings: AppSettings { locked { storedSettings } }
    public var backupSettings: BackupSettings { locked { storedBackupSettings } }
    /// Everything at once, so that it fits together.
    public var snapshot: JournalDatabasePayload { locked { store } }

    /// - Parameter saveDelay: how long changes are collected before they are written, away from the main thread.
    ///   0 writes each one at once. With a delay, `flush` has to be called when the app leaves the screen.
    public init(baseDirectory: URL, saveDelay: TimeInterval = 0) {
        self.baseDirectory = baseDirectory
        self.mediaDirectory = baseDirectory.appendingPathComponent("media", isDirectory: true)
        try? FileManager.default.createDirectory(at: mediaDirectory, withIntermediateDirectories: true)
        self.dataFile = DataFile(url: baseDirectory.appendingPathComponent("journal.json"), delay: saveDelay)
        self.settingsFile = DataFile(url: baseDirectory.appendingPathComponent("settings.json"), delay: saveDelay)
        self.backupSettingsFile = DataFile(url: baseDirectory.appendingPathComponent("backup_settings.json"), delay: saveDelay)
        load()
        purgeExpiredTrash()
    }

    public static func defaultLocation() -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        return docs.appendingPathComponent("Journal", isDirectory: true)
    }

    public func mediaURL(for fileName: String) -> URL {
        // Never outside the media folder, wherever the name came from.
        mediaDirectory.appendingPathComponent(JournalAttachment.isSafe(fileName: fileName) ? fileName : "missing")
    }

    @discardableResult
    private func locked<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try body()
    }

    /// Changes the data. It is saved when the body says that something is different now.
    private func change(_ body: (inout JournalDatabasePayload) -> Bool) {
        locked {
            guard body(&store) else { return }
            let copy = store
            dataFile.save { try JSONEncoder().encode(copy) }
        }
    }

    private static var nowMillis: Int64 { Int64(Date().timeIntervalSince1970 * 1000) }

    // MARK: - Loading & saving

    private func load() {
        let settings = settingsFile.load { try JSONDecoder().decode(AppSettings.self, from: $0) }
        let backup = backupSettingsFile.load { try JSONDecoder().decode(BackupSettings.self, from: $0) }
        let base = baseDirectory
        // Never re-seed demo entries or habits if the user intentionally emptied their journal!
        var data = dataFile.load { raw -> JournalDatabasePayload in
            let read = try JournalDatabasePayload.decode(raw)
            if read.unreadable > 0 {
                // The next change would write the file without what could not be read. Keep it, so nothing is gone for good.
                try? raw.write(to: base.appendingPathComponent("journal-incomplete.json"), options: .withoutOverwriting)
            }
            return read
        } ?? JournalDatabasePayload()
        data.tidy()
        locked {
            storedSettings = settings ?? AppSettings()
            storedBackupSettings = backup ?? BackupSettings()
            store = data
        }
    }

    /// Writes what is still waiting. Returns when it is on disk.
    public func flush() {
        dataFile.flush()
        settingsFile.flush()
        backupSettingsFile.flush()
    }

    public func save() { change { _ in true } }

    public static func defaultNotebooks() -> [JournalNotebook] {
        [
            JournalNotebook(id: "personal", name: "Personal", color: JournalPalettes.journalColors[0], sortOrder: 0),
        ]
    }

    /// All available templates: user custom templates followed by Android's 9 built-in templates.
    public var allTemplates: [JournalTemplate] {
        templates.sorted { $0.sortOrder < $1.sortOrder } + Templates.builtIn
    }

    public func updateSettings(_ transform: (inout AppSettings) -> Void) {
        locked {
            transform(&storedSettings)
            let copy = storedSettings
            settingsFile.save { try JSONEncoder().encode(copy) }
        }
    }

    public func updateBackupSettings(_ transform: (inout BackupSettings) -> Void) {
        locked {
            transform(&storedBackupSettings)
            let copy = storedBackupSettings
            backupSettingsFile.save { try JSONEncoder().encode(copy) }
        }
    }

    // MARK: - Entries CRUD & Journal-Linked Habit Sync

    /// Saves an entry, recalculating local `dayEpoch`, `hour`, `wordCount`, and `updatedAt`,
    /// then syncs any journal-linked habits for the affected day(s).
    /// Photos and voice notes that the entry had before and no longer has are deleted.
    /// Returns any habits that newly completed for `today`.
    @discardableResult
    public func saveEntry(_ entry: JournalEntry, todayEpoch: Int64 = EpochDay.today()) -> [Habit] {
        var e = entry
        e.createdAt = EpochDay.sane(millis: e.createdAt)
        e.dayEpoch = EpochDay.from(millis: e.createdAt, zoneId: e.zoneId)
        e.hour = EpochDay.hour(forMillis: e.createdAt, zoneId: e.zoneId)
        e.wordCount = JournalEntry.calculateWordCount(title: e.title, body: e.body)
        e.updatedAt = Self.nowMillis
        let saved = e

        var completed: [Habit] = []
        var unused: [String] = []
        change { data in
            var days: Set<Int64> = [saved.dayEpoch]
            if let index = data.entries.firstIndex(where: { $0.id == saved.id }) {
                days.insert(data.entries[index].dayEpoch)
                unused = data.entries[index].attachments.map(\.fileName)
                data.entries[index] = saved
            } else {
                data.entries.append(saved)
            }
            unused = Self.unreferenced(unused, in: data)
            completed = Self.syncLinkedHabits(&data, days: days, today: todayEpoch)
            return true
        }
        removeMediaFiles(unused)
        return completed
    }

    public func entry(id: String) -> JournalEntry? {
        locked { store.entries.first { $0.id == id } }
    }

    @discardableResult
    public func toggleTask(entryId: String, line: Int, todayEpoch: Int64 = EpochDay.today()) -> [Habit] {
        var completed: [Habit] = []
        change { data in
            guard let index = data.entries.firstIndex(where: { $0.id == entryId }) else { return false }
            let body = Md.toggleTask(data.entries[index].body, line: line)
            guard body != data.entries[index].body else { return false }
            data.entries[index].body = body
            data.entries[index].wordCount = JournalEntry.calculateWordCount(title: data.entries[index].title, body: body)
            data.entries[index].updatedAt = Self.nowMillis
            completed = Self.syncLinkedHabits(&data, days: [data.entries[index].dayEpoch], today: todayEpoch)
            return true
        }
        return completed
    }

    public func toggleStar(entryId: String) {
        change { data in
            guard let index = data.entries.firstIndex(where: { $0.id == entryId }) else { return false }
            data.entries[index].starred.toggle()
            data.entries[index].updatedAt = Self.nowMillis
            return true
        }
    }

    public func moveEntries(ids: [String], toJournalId: String) {
        change { data in
            guard data.notebooks.contains(where: { $0.id == toJournalId }) else { return false }
            let chosen = Set(ids)
            for index in data.entries.indices where chosen.contains(data.entries[index].id) {
                data.entries[index].journalId = toJournalId
                data.entries[index].updatedAt = Self.nowMillis
            }
            return true
        }
    }

    @discardableResult
    public func duplicateEntry(id: String) -> JournalEntry? {
        guard let original = entry(id: id) else { return nil }
        let newId = UUID().uuidString
        let copy = JournalEntry(
            id: newId,
            journalId: original.journalId,
            title: original.title.isEmpty ? "" : "\(original.title) (copy)",
            body: original.body,
            createdAt: Self.nowMillis,
            zoneId: TimeZone.current.identifier,
            mood: original.mood,
            starred: false,
            placeName: original.placeName,
            latitude: original.latitude,
            longitude: original.longitude,
            weather: original.weather,
            tags: original.tags,
            people: original.people,
            // Both entries use the same files. They are deleted with the last one.
            attachments: original.attachments.map { attachment in
                var copied = attachment
                copied.id = UUID().uuidString
                copied.entryId = newId
                return copied
            },
            deletedAt: nil
        )
        saveEntry(copy)
        return entry(id: newId)
    }

    public func deleteEntry(id: String, todayEpoch: Int64 = EpochDay.today()) {
        trashEntries(ids: [id], todayEpoch: todayEpoch)
    }

    public func trashEntries(ids: [String], todayEpoch: Int64 = EpochDay.today()) {
        setDeleted(ids: ids, to: Self.nowMillis, today: todayEpoch)
    }

    public func restoreEntries(ids: [String], todayEpoch: Int64 = EpochDay.today()) {
        setDeleted(ids: ids, to: nil, today: todayEpoch)
    }

    private func setDeleted(ids: [String], to time: Int64?, today: Int64) {
        change { data in
            let chosen = Set(ids)
            var days = Set<Int64>()
            for index in data.entries.indices where chosen.contains(data.entries[index].id) {
                data.entries[index].deletedAt = time
                data.entries[index].updatedAt = Self.nowMillis
                days.insert(data.entries[index].dayEpoch)
            }
            guard !days.isEmpty else { return false }
            _ = Self.syncLinkedHabits(&data, days: days, today: today)
            return true
        }
    }

    public func permanentlyDeleteEntry(id: String) {
        permanentlyDeleteEntries(ids: [id])
    }

    public func permanentlyDeleteEntries(ids: [String]) {
        var unused: [String] = []
        change { data in
            let chosen = Set(ids)
            let removed = data.entries.filter { chosen.contains($0.id) }
            guard !removed.isEmpty else { return false }
            data.entries.removeAll { chosen.contains($0.id) }
            unused = Self.unreferenced(removed.flatMap { $0.attachments.map(\.fileName) }, in: data)
            return true
        }
        removeMediaFiles(unused)
    }

    public func emptyTrash() {
        permanentlyDeleteEntries(ids: entries.filter { $0.deletedAt != nil }.map(\.id))
    }

    /// Removes entries trashed more than 30 days ago.
    public func purgeExpiredTrash(nowMillis: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) {
        let thirtyDaysMs: Int64 = 30 * 86_400 * 1000
        let expired = entries.compactMap { e -> String? in
            guard let deleted = e.deletedAt, nowMillis - thirtyDaysMs >= deleted else { return nil }
            return e.id
        }
        if !expired.isEmpty { permanentlyDeleteEntries(ids: expired) }
    }

    public func onThisDayEntries(todayEpoch: Int64 = EpochDay.today()) -> [JournalEntry] {
        let (todayYear, todayMonth, todayDay) = EpochDay.components(for: todayEpoch)
        return entries.filter { e in
            guard e.deletedAt == nil else { return false }
            let (y, m, d) = EpochDay.components(for: e.dayEpoch)
            return y < todayYear && m == todayMonth && d == todayDay
        }.sorted { $0.dayEpoch > $1.dayEpoch }
    }

    // MARK: - Media Files

    public func saveMedia(data: Data, fileExtension: String) throws -> String {
        let fileName = "\(UUID().uuidString.lowercased()).\(fileExtension)"
        try FileManager.default.createDirectory(at: mediaDirectory, withIntermediateDirectories: true)
        try data.write(to: mediaURL(for: fileName), options: .atomic)
        return fileName
    }

    /// Takes over a finished file, for example a recording, without reading it into memory.
    public func saveMedia(movingFrom file: URL, fileExtension: String) throws -> String {
        let fileName = "\(UUID().uuidString.lowercased()).\(fileExtension)"
        try FileManager.default.createDirectory(at: mediaDirectory, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: file, to: mediaURL(for: fileName))
        return fileName
    }

    /// Deletes a file, unless an entry still uses it.
    public func deleteMedia(fileName: String) {
        removeMediaFiles(Self.unreferenced([fileName], in: snapshot))
    }

    private static func unreferenced(_ names: [String], in data: JournalDatabasePayload) -> [String] {
        guard !names.isEmpty else { return [] }
        var left = Set(names)
        for entry in data.entries where !entry.attachments.isEmpty {
            for attachment in entry.attachments { left.remove(attachment.fileName) }
            if left.isEmpty { break }
        }
        return Array(left)
    }

    private func removeMediaFiles(_ names: [String]) {
        for name in names where JournalAttachment.isSafe(fileName: name) {
            try? FileManager.default.removeItem(at: mediaURL(for: name))
        }
    }

    // MARK: - Notebooks CRUD

    public func saveNotebook(_ notebook: JournalNotebook) {
        change { data in
            if let index = data.notebooks.firstIndex(where: { $0.id == notebook.id }) {
                data.notebooks[index] = notebook
            } else {
                var new = notebook
                new.sortOrder = (data.notebooks.map(\.sortOrder).max() ?? -1) + 1
                data.notebooks.append(new)
            }
            return true
        }
    }

    /// Deletes a notebook, moving its entries to the first remaining notebook (cannot delete the last notebook).
    public func deleteNotebook(id: String) {
        change { data in
            let others = data.notebooks.filter { $0.id != id }.sorted { $0.sortOrder < $1.sortOrder }
            guard others.count < data.notebooks.count, let first = others.first else { return false }
            for index in data.entries.indices where data.entries[index].journalId == id {
                data.entries[index].journalId = first.id
            }
            data.notebooks.removeAll { $0.id == id }
            if data.activeNotebookId == id { data.activeNotebookId = nil }
            return true
        }
    }

    public func setActiveNotebook(id: String?) {
        change { data in
            guard data.activeNotebookId != id else { return false }
            data.activeNotebookId = id
            return true
        }
    }

    // MARK: - Tags & People Management

    public func renameTag(from oldTag: String, to newRaw: String) {
        let target = TagNames.normalize(newRaw)
        guard !target.isEmpty, target != oldTag else { return }
        change { data in
            for index in data.entries.indices where data.entries[index].tags.contains(oldTag) {
                var seen = Set<String>()
                data.entries[index].tags = data.entries[index].tags
                    .map { $0 == oldTag ? target : $0 }
                    .filter { seen.insert($0).inserted }
                data.entries[index].updatedAt = Self.nowMillis
            }
            return true
        }
    }

    public func deleteTag(_ tag: String) {
        change { data in
            for index in data.entries.indices where data.entries[index].tags.contains(tag) {
                data.entries[index].tags.removeAll { $0 == tag }
                data.entries[index].updatedAt = Self.nowMillis
            }
            return true
        }
    }

    public func renamePerson(from oldPerson: String, to newRaw: String) {
        // The name goes through the same rules as in the editor. A comma would otherwise make two people of it.
        guard let target = TagNames.parsePeople(newRaw).first, target != oldPerson else { return }
        change { data in
            for index in data.entries.indices where data.entries[index].people.contains(oldPerson) {
                var seen = Set<String>()
                data.entries[index].people = data.entries[index].people
                    .map { $0 == oldPerson ? target : $0 }
                    .filter { seen.insert($0.lowercased()).inserted }
                data.entries[index].updatedAt = Self.nowMillis
            }
            return true
        }
    }

    public func deletePerson(_ person: String) {
        change { data in
            for index in data.entries.indices where data.entries[index].people.contains(person) {
                data.entries[index].people.removeAll { $0 == person }
                data.entries[index].updatedAt = Self.nowMillis
            }
            return true
        }
    }

    // MARK: - Templates CRUD

    public func saveTemplate(_ template: JournalTemplate) {
        change { data in
            var t = template
            t.builtIn = false
            if let index = data.templates.firstIndex(where: { $0.id == t.id }) {
                data.templates[index] = t
            } else {
                t.sortOrder = (data.templates.map(\.sortOrder).max() ?? -1) + 1
                data.templates.append(t)
            }
            return true
        }
    }

    public func deleteTemplate(id: String) {
        change { data in
            data.templates.removeAll { $0.id == id }
            return true
        }
    }

    // MARK: - Habits CRUD & Progress

    public func saveHabit(_ habit: Habit, todayEpoch: Int64 = EpochDay.today()) {
        change { data in
            if let index = data.habits.firstIndex(where: { $0.id == habit.id }) {
                data.habits[index] = habit
            } else {
                var new = habit
                new.sortOrder = (data.habits.map(\.sortOrder).max() ?? -1) + 1
                data.habits.append(new)
            }
            if habit.journalLinked && !habit.archived {
                // Backfill today from existing journaling when linking a habit
                _ = Self.syncLinkedHabits(&data, days: [todayEpoch], today: todayEpoch)
            }
            return true
        }
    }

    public func archiveHabit(id: String, archived: Bool) {
        change { data in
            guard let index = data.habits.firstIndex(where: { $0.id == id }) else { return false }
            data.habits[index].archived = archived
            return true
        }
    }

    public func deleteHabit(id: String) {
        change { data in
            data.habits.removeAll { $0.id == id }
            data.habitRecords.removeAll { $0.habitId == id }
            return true
        }
    }

    public func toggleHabit(habitId: String, dayEpoch: Int64) {
        changeRecord(habitId: habitId, dayEpoch: dayEpoch) { habit, record in
            if record.completed {
                record.value = 0
                record.completed = false
            } else {
                // What was logged already stays when it is more than the goal.
                record.value = max(record.value, max(habit.targetValue, 1.0))
                record.completed = true
            }
        }
    }

    public func incrementHabit(habitId: String, dayEpoch: Int64, delta: Double) {
        changeRecord(habitId: habitId, dayEpoch: dayEpoch) { habit, record in
            record.value = max(0.0, record.value + delta)
            record.completed = record.value >= max(habit.targetValue, 1.0)
        }
    }

    public func setHabitValue(habitId: String, dayEpoch: Int64, value: Double, notes: String) {
        changeRecord(habitId: habitId, dayEpoch: dayEpoch) { habit, record in
            record.value = value.isFinite ? max(0.0, value) : 0.0
            record.completed = record.value >= (habit.type == .yesNo ? 1.0 : max(habit.targetValue, 1.0))
            record.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    /// Changes what a habit has on a day. A day without a value and without a note has no record.
    private func changeRecord(habitId: String, dayEpoch: Int64, _ body: (Habit, inout HabitRecord) -> Void) {
        change { data in
            guard let habit = data.habits.first(where: { $0.id == habitId }) else { return false }
            let index = data.habitRecords.firstIndex { $0.habitId == habitId && $0.dayEpoch == dayEpoch }
            var record = index.map { data.habitRecords[$0] }
                ?? HabitRecord(habitId: habitId, dayEpoch: dayEpoch, value: 0, completed: false)
            body(habit, &record)
            record.updatedAt = Self.nowMillis
            let isEmpty = record.value == 0 && !record.completed
                && record.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            if let index {
                if isEmpty { data.habitRecords.remove(at: index) } else { data.habitRecords[index] = record }
            } else if isEmpty {
                return false
            } else {
                data.habitRecords.append(record)
            }
            return true
        }
    }

    public func habitProgress(forDay dayEpoch: Int64, todayEpoch: Int64 = EpochDay.today(), includeArchived: Bool = false) -> [HabitProgress] {
        let now = snapshot
        let recordsByHabit = Dictionary(grouping: now.habitRecords, by: \.habitId)
        return now.habits.filter { includeArchived || !$0.archived }.sorted { $0.sortOrder < $1.sortOrder }.map { habit in
            let records = recordsByHabit[habit.id] ?? []
            let (current, best) = JournalHabit.calculateStreaks(habit: habit, records: records, todayEpoch: todayEpoch)
            return HabitProgress(
                habit: habit,
                record: records.first { $0.dayEpoch == dayEpoch },
                isScheduled: JournalHabit.isScheduledOn(habit, dayEpoch: dayEpoch),
                currentStreak: current,
                bestStreak: best,
                completionRate30Days: JournalHabit.completionRate(habit: habit, records: records, todayEpoch: todayEpoch, windowDays: 30)
            )
        }
    }

    static func syncLinkedHabits(_ data: inout JournalDatabasePayload, days: Set<Int64>, today: Int64) -> [Habit] {
        let linked = data.habits.filter { $0.journalLinked && !$0.archived }
        guard !linked.isEmpty else { return [] }

        var completedToday: [Habit] = []
        for day in days {
            let written = data.entries.filter { $0.deletedAt == nil && $0.dayEpoch == day && $0.hasContent }
            let summary = JournalDay(entries: written.count, words: written.reduce(0) { $0 + $1.wordCount })

            for habit in linked {
                let index = data.habitRecords.firstIndex { $0.habitId == habit.id && $0.dayEpoch == day }
                let existing = index.map { data.habitRecords[$0] }
                switch JournalHabit.plan(habit: habit, existing: existing, day: summary, mayLower: day >= today) {
                case .keep:
                    break
                case .remove:
                    if let index { data.habitRecords.remove(at: index) }
                case .write(let value, let completed):
                    let record = HabitRecord(
                        habitId: habit.id, dayEpoch: day, value: value, completed: completed,
                        notes: existing?.notes ?? "", updatedAt: nowMillis
                    )
                    if let index { data.habitRecords[index] = record } else { data.habitRecords.append(record) }
                    if completed, existing?.completed != true, day == today { completedToday.append(habit) }
                }
            }
        }
        return completedToday
    }

    // MARK: - Import

    /// Puts imported data in place. The files that belong to it must be in the media folder already.
    func apply(_ incoming: ImportedJournal, mode: ImportMode) -> ImportReport {
        var report = ImportReport()
        report.unreadable = incoming.unreadable
        var unused: [String] = []
        var hadEntries = false

        change { data in
            hadEntries = !data.entries.isEmpty
            if mode == .replace {
                let before = data.entries.flatMap { $0.attachments.map(\.fileName) }
                data.notebooks = incoming.notebooks
                data.entries = incoming.entries
                data.templates = incoming.templates
                // Backups made before habits existed say nothing about habits, so the ones here stay.
                if incoming.describesHabits {
                    data.habits = incoming.habits
                    data.habitRecords = incoming.records
                }
                data.tidy()
                report.added = data.entries.count
                report.habitsImported = incoming.describesHabits ? data.habits.count : 0
                unused = Self.unreferenced(before, in: data)
                return true
            }

            let knownNotebooks = Set(data.notebooks.map(\.id))
            data.notebooks += incoming.notebooks.filter { !knownNotebooks.contains($0.id) }

            var places = Dictionary(data.entries.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: { $1 })
            for entry in incoming.entries {
                if let place = places[entry.id] {
                    if entry.updatedAt > data.entries[place].updatedAt {
                        unused += data.entries[place].attachments.map(\.fileName)
                        data.entries[place] = entry
                        report.updated += 1
                    } else {
                        report.skipped += 1
                    }
                } else {
                    places[entry.id] = data.entries.count
                    data.entries.append(entry)
                    report.added += 1
                }
            }

            let knownTemplates = Set(data.templates.map(\.id))
            data.templates += incoming.templates.filter { !knownTemplates.contains($0.id) }

            let knownHabits = Set(data.habits.map(\.id))
            let newHabits = incoming.habits.filter { !knownHabits.contains($0.id) }
            data.habits += newHabits
            report.habitsImported = newHabits.count

            // A check-off belongs to a habit. One for a habit that isn't here would never be seen again.
            let allHabits = Set(data.habits.map(\.id))
            var recordPlaces = Dictionary(data.habitRecords.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: { $1 })
            for record in incoming.records where allHabits.contains(record.habitId) {
                if let place = recordPlaces[record.id] {
                    if record.updatedAt > data.habitRecords[place].updatedAt { data.habitRecords[place] = record }
                } else {
                    recordPlaces[record.id] = data.habitRecords.count
                    data.habitRecords.append(record)
                }
            }
            data.tidy()
            unused = Self.unreferenced(unused, in: data)
            return true
        }

        if let settings = incoming.settings, mode == .replace || !hadEntries {
            updateSettings { settings.restore(into: &$0) }
        }
        // The new journal has to be on disk before the files of the old one go.
        flush()
        if !dataFile.isBlocked { removeMediaFiles(unused) }
        return report
    }
}
