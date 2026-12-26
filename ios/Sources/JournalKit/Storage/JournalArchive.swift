import Foundation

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
    /// Things in the file that made no sense.
    public var unreadable: Int = 0

    public init(added: Int = 0, updated: Int = 0, skipped: Int = 0, media: Int = 0, habitsImported: Int = 0, unreadable: Int = 0) {
        self.added = added
        self.updated = updated
        self.skipped = skipped
        self.media = media
        self.habitsImported = habitsImported
        self.unreadable = unreadable
    }

    public var summary: String {
        var parts: [String] = []
        if added > 0 { parts.append(JournalFmt.count(added, "new entry")) }
        if updated > 0 { parts.append("\(updated) updated") }
        if habitsImported > 0 { parts.append(JournalFmt.count(habitsImported, "habit")) }
        if media > 0 { parts.append(media == 1 ? "1 photo or voice note" : "\(media) photos and voice notes") }
        var text: String
        if parts.isEmpty {
            text = skipped > 0 ? "Nothing new, everything in it was already here" : "Nothing new to import"
        } else {
            text = parts.joined(separator: ", ") + (skipped > 0 ? " (\(skipped) already here)" : "")
        }
        if unreadable > 0 { text += ". \(JournalFmt.count(unreadable, "item")) could not be read" }
        return text + "."
    }
}

public enum ImportError: LocalizedError, Equatable {
    case notABackup
    case newerVersion
    case dataUnavailable

    public var errorDescription: String? {
        switch self {
        case .notABackup: return "This isn't a Journal backup. Nothing was changed."
        case .newerVersion: return "This backup was made by a newer version of Journal. Update the app to read it."
        case .dataUnavailable: return "Your journal could not be read when the app started. Open the app again before you import anything."
        }
    }
}

/// What a backup or another file holds, before it is taken over.
struct ImportedJournal {
    var notebooks: [JournalNotebook] = []
    var entries: [JournalEntry] = []
    var habits: [Habit] = []
    var records: [HabitRecord] = []
    var templates: [JournalTemplate] = []
    var settings: PortableSettings?
    var describesHabits = true
    var unreadable = 0
}

/// The settings in a backup, in the form of the Android app: names of its own, and values with a letter for their kind.
/// The lock and the places for the backups stay on the phone, as they do there.
struct PortableSettings: Codable {
    private var values: [String: String]

    init(_ s: AppSettings) {
        values = [
            "theme": "s:\(s.theme.rawValue)",
            "text_size": "s:\(s.textSize.rawValue)",
            "serif": "b:\(s.serif)",
            "week_start": "i:\(s.weekStart)",
            "show_prompts": "b:\(s.showPrompts)",
            "weather_lookup": "b:\(s.weatherLookup)",
            "rem_enabled": "b:\(s.reminderEnabled)",
            "rem_hour": "i:\(s.reminderHour)",
            "rem_minute": "i:\(s.reminderMinute)",
            "rem_days": "i:\(s.reminderDays)",
            "rem_skip_if_written": "b:\(s.reminderSkipIfWritten)",
        ]
    }

    init(from decoder: Decoder) throws { values = try decoder.singleValueContainer().decode([String: String].self) }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(values)
    }

    private func text(_ key: String) -> String? {
        guard let value = values[key], value.hasPrefix("s:") else { return nil }
        return String(value.dropFirst(2))
    }

    private func number(_ key: String, _ range: ClosedRange<Int>) -> Int? {
        guard let value = values[key], value.hasPrefix("i:"), let n = Int(value.dropFirst(2)), range.contains(n) else { return nil }
        return n
    }

    private func flag(_ key: String) -> Bool? {
        switch values[key] {
        case "b:true": return true
        case "b:false": return false
        default: return nil
        }
    }

    func restore(into s: inout AppSettings) {
        s.theme = text("theme").flatMap(ThemeMode.init(rawValue:)) ?? s.theme
        s.textSize = text("text_size").flatMap(TextSize.init(rawValue:)) ?? s.textSize
        s.serif = flag("serif") ?? s.serif
        s.weekStart = number("week_start", 0...7) ?? s.weekStart
        s.showPrompts = flag("show_prompts") ?? s.showPrompts
        s.weatherLookup = flag("weather_lookup") ?? s.weatherLookup
        s.reminderEnabled = flag("rem_enabled") ?? s.reminderEnabled
        s.reminderHour = number("rem_hour", 0...23) ?? s.reminderHour
        s.reminderMinute = number("rem_minute", 0...59) ?? s.reminderMinute
        s.reminderDays = number("rem_days", 1...127) ?? s.reminderDays
        s.reminderSkipIfWritten = flag("rem_skip_if_written") ?? s.reminderSkipIfWritten
    }
}

/// The Journal backup format, shared with the Android app (`Archive.kt`): a zip with
/// manifest.json, journals.json, templates.json, habits.json, habit_records.json, settings.json,
/// entries.jsonl (one entry per line) and media/<file>.
enum JournalArchive {
    static let format = 1

    // MARK: - Writing

    static func write(
        _ data: JournalDatabasePayload, settings: AppSettings, to file: URL,
        media: ((String) -> URL)?, appVersion: String
    ) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys

        var lines = Data()
        var names = Set<String>()
        for entry in data.entries {
            lines.append(try encoder.encode(EntryDto(entry)))
            lines.append(0x0A)
            for attachment in entry.attachments { names.insert(attachment.fileName) }
        }
        let files = media.map { place in names.sorted().filter { FileManager.default.fileExists(atPath: place($0).path) } } ?? []

        let zip = try ZipWriter(to: file)
        try zip.add("manifest.json", encoder.encode(ManifestDto(
            format: format, app: "Journal", createdAt: Int64(Date().timeIntervalSince1970 * 1000), appVersion: appVersion,
            entryCount: data.entries.count, mediaCount: files.count, includesMedia: media != nil
        )))
        try zip.add("journals.json", encoder.encode(data.notebooks.map(JournalDto.init)))
        try zip.add("templates.json", encoder.encode(data.templates.map(TemplateDto.init)))
        try zip.add("habits.json", encoder.encode(data.habits.map(HabitDto.init)))
        try zip.add("habit_records.json", encoder.encode(data.habitRecords))
        try zip.add("settings.json", encoder.encode(PortableSettings(settings)))
        try zip.add("entries.jsonl", lines)
        if let media {
            for name in files {
                try Task.checkCancellation()
                try autoreleasepool {
                    try zip.add("media/\(name)", Data(contentsOf: media(name), options: .mappedIfSafe), pack: false)
                }
            }
        }
        try zip.finish()
    }

    // MARK: - Reading

    /// Reads all of a backup before anything is changed. `takeMedia` gets each photo and voice note.
    static func read(_ data: Data, exists: (String) -> Bool, takeMedia: (String, Data) throws -> Void) throws -> ImportedJournal {
        let zip = try ZipReader(data)
        let decoder = JSONDecoder()
        guard let manifestData = try zip.read("manifest.json"),
              let manifest = try? decoder.decode(ManifestDto.self, from: manifestData),
              let lines = try zip.read("entries.jsonl") else { throw ImportError.notABackup }
        guard manifest.format <= format else { throw ImportError.newerVersion }

        var result = ImportedJournal()
        func list<Dto: Decodable>(_ name: String, _ type: Dto.Type) throws -> [Dto] {
            guard let raw = try zip.read(name) else { return [] }
            guard let found = try? decoder.decode(Lossy<Dto>.self, from: raw) else {
                throw ZipArchive.ZipError.decompressionFailed(name)
            }
            result.unreadable += found.skipped
            return found.elements
        }
        result.notebooks = try list("journals.json", JournalDto.self).map(\.notebook)
        result.templates = try list("templates.json", TemplateDto.self).map(\.template)
        result.habits = try list("habits.json", HabitDto.self).map(\.habit)
        result.records = try list("habit_records.json", HabitRecord.self)
        result.describesHabits = zip.contains("habits.json")
        if let raw = try zip.read("settings.json") { result.settings = try? decoder.decode(PortableSettings.self, from: raw) }

        for line in lines.split(separator: 0x0A) where line.contains(where: { $0 != 0x20 && $0 != 0x0D && $0 != 0x09 }) {
            if let dto = try? decoder.decode(EntryDto.self, from: Data(line)) {
                result.entries.append(dto.entry)
            } else {
                result.unreadable += 1
            }
        }

        guard manifest.includesMedia else { return result }
        for name in zip.names where name.hasPrefix("media/") {
            try Task.checkCancellation()
            let file = String(name.dropFirst("media/".count))
            guard JournalAttachment.isSafe(fileName: file) else {
                result.unreadable += 1
                continue
            }
            if exists(file) { continue }
            try autoreleasepool {
                if let content = try zip.read(name) { try takeMedia(file, content) }
            }
        }
        // A photo that is neither in the backup nor on the phone would only be a grey box.
        for index in result.entries.indices where !result.entries[index].attachments.isEmpty {
            result.entries[index].attachments.removeAll { !JournalAttachment.isSafe(fileName: $0.fileName) || !exists($0.fileName) }
        }
        return result
    }
}

// MARK: - What the files look like (Android Archive.kt)

/// Android keeps colors in 32 bits with a sign. A bigger number would make it refuse the whole backup.
private enum ArchiveColor {
    static func write(_ color: Int64) -> Int { Int(Int32(truncatingIfNeeded: color)) }
    static func read(_ color: Int) -> Int64 { Int64(UInt32(truncatingIfNeeded: color)) }
}

private struct ManifestDto: Codable {
    var format: Int
    var app: String
    var createdAt: Int64
    var appVersion: String
    var entryCount: Int
    var mediaCount: Int
    var includesMedia: Bool

    init(format: Int, app: String, createdAt: Int64, appVersion: String, entryCount: Int, mediaCount: Int, includesMedia: Bool) {
        self.format = format
        self.app = app
        self.createdAt = createdAt
        self.appVersion = appVersion
        self.entryCount = entryCount
        self.mediaCount = mediaCount
        self.includesMedia = includesMedia
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        format = c.value(.format, or: 1)
        app = c.value(.app, or: "Journal")
        createdAt = c.value(.createdAt, or: 0)
        appVersion = c.value(.appVersion, or: "")
        entryCount = c.value(.entryCount, or: 0)
        mediaCount = c.value(.mediaCount, or: 0)
        includesMedia = c.value(.includesMedia, or: true)
    }
}

private struct JournalDto: Codable {
    var id: String
    var name: String
    var color: Int
    var sortOrder: Int
    var createdAt: Int64

    init(_ n: JournalNotebook) {
        id = n.id
        name = n.name
        color = ArchiveColor.write(n.color)
        sortOrder = n.sortOrder
        createdAt = n.createdAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = c.value(.name, or: "Journal")
        color = c.value(.color, or: 0)
        sortOrder = c.value(.sortOrder, or: 0)
        createdAt = c.value(.createdAt, or: 0)
    }

    var notebook: JournalNotebook {
        JournalNotebook(
            id: id, name: name, color: color == 0 ? JournalPalettes.journalColors[0] : ArchiveColor.read(color),
            sortOrder: sortOrder, createdAt: createdAt
        )
    }
}

private struct TemplateDto: Codable {
    var id: String
    var name: String
    var title: String
    var body: String
    var tags: String
    var sortOrder: Int

    init(_ t: JournalTemplate) {
        id = t.id
        name = t.name
        title = t.title
        body = t.body
        tags = t.tags.joined(separator: ",")
        sortOrder = t.sortOrder
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = c.value(.name, or: "Template")
        title = c.value(.title, or: "")
        body = c.value(.body, or: "")
        tags = c.value(.tags, or: "")
        sortOrder = c.value(.sortOrder, or: 0)
    }

    var template: JournalTemplate {
        JournalTemplate(id: id, name: name, title: title, body: body, tags: TagNames.parse(tags), sortOrder: sortOrder)
    }
}

private struct HabitDto: Codable {
    var id: String
    var name: String
    var description: String
    var color: Int
    var icon: String
    var type: Int
    var targetValue: Double
    var unit: String
    var frequencyType: Int
    var daysOfWeek: Int
    var targetDaysPerWeek: Int
    var reminderTime: String?
    var archived: Bool
    var sortOrder: Int
    var createdAt: Int64
    var journalLinked: Bool

    init(_ h: Habit) {
        id = h.id
        name = h.name
        description = h.description
        color = ArchiveColor.write(h.color)
        icon = h.icon
        type = h.type.rawValue
        targetValue = h.targetValue
        unit = h.unit
        frequencyType = h.frequencyType.rawValue
        daysOfWeek = h.daysOfWeek
        targetDaysPerWeek = h.targetDaysPerWeek
        reminderTime = h.reminderTime
        archived = h.archived
        sortOrder = h.sortOrder
        createdAt = h.createdAt
        journalLinked = h.journalLinked
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = c.value(.name, or: "Habit")
        description = c.value(.description, or: "")
        color = c.value(.color, or: 0)
        icon = c.value(.icon, or: "✓")
        type = c.value(.type, or: 0)
        targetValue = c.value(.targetValue, or: 1.0)
        unit = c.value(.unit, or: "")
        frequencyType = c.value(.frequencyType, or: 0)
        daysOfWeek = c.value(.daysOfWeek, or: 127)
        targetDaysPerWeek = c.value(.targetDaysPerWeek, or: 7)
        reminderTime = c.optional(.reminderTime)
        archived = c.value(.archived, or: false)
        sortOrder = c.value(.sortOrder, or: 0)
        createdAt = c.value(.createdAt, or: 0)
        journalLinked = c.value(.journalLinked, or: false)
    }

    var habit: Habit {
        Habit(
            id: id, name: name, description: description,
            color: color == 0 ? JournalPalettes.habitColors[0] : ArchiveColor.read(color), icon: icon,
            type: HabitType(rawValue: type) ?? .yesNo, targetValue: targetValue, unit: unit,
            frequencyType: FrequencyType(rawValue: frequencyType) ?? .everyDay, daysOfWeek: daysOfWeek,
            targetDaysPerWeek: targetDaysPerWeek, reminderTime: reminderTime, archived: archived,
            sortOrder: sortOrder, createdAt: createdAt, journalLinked: journalLinked
        )
    }
}

private struct AttachmentDto: Codable {
    var id: String
    var kind: Int
    var fileName: String
    var mime: String
    var sizeBytes: Int64
    var durationMs: Int64
    var width: Int
    var height: Int
    var caption: String
    var sortOrder: Int
    var createdAt: Int64

    init(_ a: JournalAttachment) {
        id = a.id
        kind = a.kind.rawValue
        fileName = a.fileName
        mime = a.mime
        sizeBytes = a.sizeBytes
        durationMs = a.durationMs
        width = a.width
        height = a.height
        caption = a.caption
        sortOrder = a.sortOrder
        createdAt = a.createdAt
    }
}

private struct EntryDto: Codable {
    var id: String
    var journalId: String
    var title: String
    var body: String
    var createdAt: Int64
    var zoneId: String
    var updatedAt: Int64
    var mood: Int
    var starred: Bool
    var placeName: String
    var latitude: Double?
    var longitude: Double?
    var weather: String
    var deletedAt: Int64?
    var tags: [String]
    var people: [String]
    var attachments: [AttachmentDto]
    private var readAttachments: [JournalAttachment] = []

    enum CodingKeys: String, CodingKey {
        case id, journalId, title, body, createdAt, zoneId, updatedAt, mood, starred, placeName, latitude, longitude
        case weather, deletedAt, tags, people, attachments
    }

    init(_ e: JournalEntry) {
        id = e.id
        journalId = e.journalId
        title = e.title
        body = e.body
        createdAt = e.createdAt
        zoneId = e.zoneId
        updatedAt = e.updatedAt
        mood = e.mood.rawValue
        starred = e.starred
        placeName = e.placeName
        latitude = e.latitude
        longitude = e.longitude
        weather = e.weather
        deletedAt = e.deletedAt
        tags = e.tags
        people = e.people
        attachments = e.attachments.map(AttachmentDto.init)
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        journalId = c.value(.journalId, or: "")
        title = c.value(.title, or: "")
        body = c.value(.body, or: "")
        createdAt = EpochDay.sane(millis: try c.decode(Int64.self, forKey: .createdAt))
        zoneId = c.value(.zoneId, or: "")
        updatedAt = c.value(.updatedAt, or: 0)
        mood = c.value(.mood, or: 0)
        starred = c.value(.starred, or: false)
        placeName = c.value(.placeName, or: "")
        latitude = c.optional(.latitude)
        longitude = c.optional(.longitude)
        weather = c.value(.weather, or: "")
        deletedAt = c.optional(.deletedAt)
        tags = c.value(.tags, or: [])
        people = c.value(.people, or: [])
        attachments = []
        readAttachments = c.optional(.attachments, as: Lossy<JournalAttachment>.self)?.elements ?? []
    }

    var entry: JournalEntry {
        JournalEntry(
            id: id, journalId: journalId, title: title, body: body, createdAt: createdAt,
            // A zone that this phone doesn't know would silently become another one with every change.
            zoneId: TimeZone(identifier: zoneId) == nil ? TimeZone.current.identifier : zoneId,
            updatedAt: updatedAt == 0 ? createdAt : updatedAt, mood: Mood.from(level: mood), starred: starred,
            placeName: placeName, latitude: latitude, longitude: longitude, weather: weather, tags: tags, people: people,
            attachments: readAttachments.map { attachment in
                var mine = attachment
                mine.entryId = id
                return mine
            },
            deletedAt: deletedAt
        )
    }
}

// MARK: - Making and reading backups

public extension JournalRepository {
    /// The version of the app that a backup names as its maker.
    static var appVersion: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "" }

    /// Writes a full backup into a file. It may take a while, so it should not run on the main thread.
    func writeArchive(to file: URL, includeMedia: Bool = true, appVersion: String = JournalRepository.appVersion) throws {
        let place: ((String) -> URL)? = includeMedia ? { name in self.mediaURL(for: name) } : nil
        try JournalArchive.write(snapshot, settings: appSettings, to: file, media: place, appVersion: appVersion)
    }

    func exportZipArchive(includeMedia: Bool = true, appVersion: String = JournalRepository.appVersion) throws -> Data {
        let file = Self.temporaryFile("zip")
        defer { try? FileManager.default.removeItem(at: file) }
        try writeArchive(to: file, includeMedia: includeMedia, appVersion: appVersion)
        return try Data(contentsOf: file)
    }

    static func temporaryFile(_ ending: String) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).\(ending)")
    }

    /// Whether a passphrase is needed to open the file.
    static func isEncrypted(_ file: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return false }
        defer { try? handle.close() }
        return BackupCrypto.isEncrypted((try? handle.read(upToCount: 16)) ?? Data())
    }

    func importArchiveData(_ rawData: Data, passphrase: String? = nil, mode: ImportMode = .merge) throws -> ImportReport {
        let file = Self.temporaryFile("backup")
        defer { try? FileManager.default.removeItem(at: file) }
        try rawData.write(to: file)
        return try importArchive(from: file, passphrase: passphrase, mode: mode)
    }

    /// Takes over a backup of this app or of the Android app. Nothing is changed unless all of it can be read.
    /// It may take a while, so it should not run on the main thread.
    func importArchive(from file: URL, passphrase: String? = nil, mode: ImportMode = .merge) throws -> ImportReport {
        guard !dataFile.isBlocked else { throw ImportError.dataUnavailable }
        var plain = file
        var decrypted: URL?
        defer { if let decrypted { try? FileManager.default.removeItem(at: decrypted) } }
        if Self.isEncrypted(file) {
            guard let passphrase, !passphrase.isEmpty else { throw BackupCryptoError.emptyPassphrase }
            let target = Self.temporaryFile("zip")
            decrypted = target
            try BackupCrypto.decrypt(file, to: target, passphrase: passphrase)
            plain = target
        }

        let data = try Data(contentsOf: plain, options: .mappedIfSafe)
        var newFiles: [String] = []
        let incoming: ImportedJournal
        do {
            if ZipArchive.isZip(data) {
                try FileManager.default.createDirectory(at: mediaDirectory, withIntermediateDirectories: true)
                incoming = try JournalArchive.read(
                    data,
                    exists: { FileManager.default.fileExists(atPath: mediaURL(for: $0).path) },
                    takeMedia: { name, content in
                        newFiles.append(name)
                        try content.write(to: mediaURL(for: name), options: .atomic)
                    }
                )
            } else if let payload = try? JournalDatabasePayload.decode(data) {
                // The data file of this app.
                incoming = ImportedJournal(
                    notebooks: payload.notebooks, entries: payload.entries, habits: payload.habits,
                    records: payload.habitRecords, templates: payload.templates, unreadable: payload.unreadable
                )
            } else {
                throw ImportError.notABackup
            }
        } catch {
            for name in newFiles { try? FileManager.default.removeItem(at: mediaURL(for: name)) }
            throw error
        }
        var report = apply(incoming, mode: mode)
        report.media = newFiles.count
        return report
    }
}
