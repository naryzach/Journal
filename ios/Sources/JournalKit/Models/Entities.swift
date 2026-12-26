import Foundation

// MARK: - Palettes (Exact Android Parity)

public enum JournalPalettes {
    /// Android's 8 calm journal notebook colors (ARGB).
    public static let journalColors: [Int64] = [
        0xFF3F7D6B, 0xFFC8643B, 0xFF4F6FA8, 0xFF8E5BA8,
        0xFFB8892B, 0xFFB04A63, 0xFF3F8F9A, 0xFF6B7A3A,
    ]

    /// Android's 9 habit colors (ARGB).
    public static let habitColors: [Int64] = [
        0xFF2E7D32, // Green
        0xFF1565C0, // Blue
        0xFFE65100, // Orange
        0xFF6A1B9A, // Purple
        0xFFC2185B, // Pink
        0xFF00838F, // Teal
        0xFFD84315, // Deep orange
        0xFF455A64, // Blue gray
        0xFFF9A825, // Amber
    ]

    /// Android's 24 emoji habit icons.
    public static let habitIcons: [String] = [
        "✓", "💧", "🏃", "📚", "🧘", "🥗", "💊", "✍️",
        "🛌", "🚶", "🎯", "⭐", "🏋️", "🍎", "☕", "🧠",
        "🧹", "🚲", "🎨", "🎵", "💰", "☀️", "🚭", "❤️",
    ]
}

// MARK: - Notebooks

public struct JournalNotebook: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var color: Int64
    public var sortOrder: Int
    public var createdAt: Int64

    public init(
        id: String = UUID().uuidString,
        name: String,
        color: Int64 = 0xFF3F7D6B,
        sortOrder: Int = 0,
        createdAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) {
        self.id = id
        self.name = name
        self.color = color
        self.sortOrder = sortOrder
        self.createdAt = createdAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = c.value(.name, or: "Journal")
        color = c.value(.color, or: 0xFF3F7D6B)
        sortOrder = c.value(.sortOrder, or: 0)
        createdAt = c.value(.createdAt, or: 0)
    }
}

// MARK: - Mood

public enum Mood: Int, Codable, CaseIterable, Sendable, Hashable {
    case none = 0
    case awful = 1
    case bad = 2
    case okay = 3
    case good = 4
    case great = 5

    public static var ratedCases: [Mood] { [.awful, .bad, .okay, .good, .great] }

    public var label: String {
        switch self {
        case .none: return "None"
        case .awful: return "Awful"
        case .bad: return "Bad"
        case .okay: return "Okay"
        case .good: return "Good"
        case .great: return "Great"
        }
    }

    public static func from(level: Int) -> Mood {
        Mood(rawValue: level) ?? .none
    }
}

// MARK: - Attachments

public enum AttachmentKind: Int, Codable, Sendable, Hashable {
    case photo = 0
    case audio = 1
}

public struct JournalAttachment: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: String
    public var entryId: String
    public var kind: AttachmentKind
    public var fileName: String
    public var mime: String
    public var sizeBytes: Int64
    public var durationMs: Int64
    public var width: Int
    public var height: Int
    public var caption: String
    public var sortOrder: Int
    public var createdAt: Int64

    public init(
        id: String = UUID().uuidString,
        entryId: String,
        kind: AttachmentKind = .photo,
        fileName: String,
        mime: String = "image/jpeg",
        sizeBytes: Int64 = 0,
        durationMs: Int64 = 0,
        width: Int = 0,
        height: Int = 0,
        caption: String = "",
        sortOrder: Int = 0,
        createdAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) {
        self.id = id
        self.entryId = entryId
        self.kind = kind
        self.fileName = fileName
        self.mime = mime
        self.sizeBytes = sizeBytes
        self.durationMs = durationMs
        self.width = width
        self.height = height
        self.caption = caption
        self.sortOrder = sortOrder
        self.createdAt = createdAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        fileName = try c.decode(String.self, forKey: .fileName)
        id = c.value(.id, or: UUID().uuidString)
        entryId = c.value(.entryId, or: "")
        kind = c.value(.kind, or: AttachmentKind.photo)
        mime = c.value(.mime, or: "")
        sizeBytes = c.value(.sizeBytes, or: 0)
        durationMs = c.value(.durationMs, or: 0)
        width = c.value(.width, or: 0)
        height = c.value(.height, or: 0)
        caption = c.value(.caption, or: "")
        sortOrder = c.value(.sortOrder, or: 0)
        createdAt = c.value(.createdAt, or: 0)
    }

    /// Names that stay inside the media folder. A name from a backup file could point anywhere.
    public static func isSafe(fileName: String) -> Bool {
        !fileName.isEmpty && fileName.count <= 200 && !fileName.hasPrefix(".") &&
            !fileName.contains("/") && !fileName.contains("\\") && !fileName.contains(":") && !fileName.contains("\0")
    }
}

// MARK: - Journal Entry

public struct JournalEntry: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: String
    public var journalId: String
    public var title: String
    public var body: String
    public var createdAt: Int64
    public var zoneId: String
    public var dayEpoch: Int64
    public var hour: Int
    public var updatedAt: Int64
    public var mood: Mood
    public var starred: Bool
    public var wordCount: Int
    public var placeName: String
    public var latitude: Double?
    public var longitude: Double?
    public var weather: String
    public var tags: [String]
    public var people: [String]
    public var attachments: [JournalAttachment]
    public var deletedAt: Int64?

    public init(
        id: String = UUID().uuidString,
        journalId: String,
        title: String = "",
        body: String = "",
        createdAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
        zoneId: String = TimeZone.current.identifier,
        dayEpoch: Int64? = nil,
        hour: Int? = nil,
        updatedAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
        mood: Mood = .none,
        starred: Bool = false,
        wordCount: Int? = nil,
        placeName: String = "",
        latitude: Double? = nil,
        longitude: Double? = nil,
        weather: String = "",
        tags: [String] = [],
        people: [String] = [],
        attachments: [JournalAttachment] = [],
        deletedAt: Int64? = nil
    ) {
        self.id = id
        self.journalId = journalId
        self.title = title
        self.body = body
        self.createdAt = createdAt
        self.zoneId = zoneId
        self.dayEpoch = dayEpoch ?? EpochDay.from(millis: createdAt, zoneId: zoneId)
        self.hour = hour ?? EpochDay.hour(forMillis: createdAt, zoneId: zoneId)
        self.updatedAt = updatedAt
        self.mood = mood
        self.starred = starred
        self.wordCount = wordCount ?? Self.calculateWordCount(title: title, body: body)
        self.placeName = placeName
        self.latitude = latitude
        self.longitude = longitude
        self.weather = weather
        self.tags = tags
        self.people = people
        self.attachments = attachments
        self.deletedAt = deletedAt
    }

    enum CodingKeys: String, CodingKey {
        case id, journalId, title, body, createdAt, zoneId, dayEpoch, hour, updatedAt
        case mood, starred, wordCount, placeName, latitude, longitude, weather
        case tags, people, attachments, photoFileNames, deletedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        journalId = c.value(.journalId, or: "")
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let created = EpochDay.sane(millis: c.value(.createdAt, or: now))
        let zone: String = c.value(.zoneId, or: TimeZone.current.identifier)
        let day: Int64 = c.value(.dayEpoch, or: Int64.max)
        let hourThen: Int = c.value(.hour, or: -1)
        let heading: String = c.value(.title, or: "")
        let text: String = c.value(.body, or: "")
        title = heading
        body = text
        createdAt = created
        zoneId = zone
        dayEpoch = EpochDay.isSane(day) ? day : EpochDay.from(millis: created, zoneId: zone)
        hour = (0...23).contains(hourThen) ? hourThen : EpochDay.hour(forMillis: created, zoneId: zone)
        updatedAt = c.value(.updatedAt, or: created)
        mood = c.value(.mood, or: Mood.none)
        starred = c.value(.starred, or: false)
        wordCount = c.value(.wordCount, or: JournalEntry.calculateWordCount(title: heading, body: text))
        placeName = c.value(.placeName, or: "")
        latitude = c.optional(.latitude)
        longitude = c.optional(.longitude)
        weather = c.value(.weather, or: "")
        tags = c.value(.tags, or: [])
        people = c.value(.people, or: [])
        deletedAt = c.optional(.deletedAt)

        if let listed = c.optional(.attachments, as: Lossy<JournalAttachment>.self) {
            attachments = listed.elements
        } else {
            let entryId = id
            let names: [String] = c.value(.photoFileNames, or: [])
            attachments = names.enumerated().map { index, name in
                JournalAttachment(entryId: entryId, kind: .photo, fileName: name, sortOrder: index, createdAt: created)
            }
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(journalId, forKey: .journalId)
        try c.encode(title, forKey: .title)
        try c.encode(body, forKey: .body)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(zoneId, forKey: .zoneId)
        try c.encode(dayEpoch, forKey: .dayEpoch)
        try c.encode(hour, forKey: .hour)
        try c.encode(updatedAt, forKey: .updatedAt)
        try c.encode(mood, forKey: .mood)
        try c.encode(starred, forKey: .starred)
        try c.encode(wordCount, forKey: .wordCount)
        try c.encode(placeName, forKey: .placeName)
        try c.encodeIfPresent(latitude, forKey: .latitude)
        try c.encodeIfPresent(longitude, forKey: .longitude)
        try c.encode(weather, forKey: .weather)
        try c.encode(tags, forKey: .tags)
        try c.encode(people, forKey: .people)
        try c.encode(attachments, forKey: .attachments)
        try c.encodeIfPresent(deletedAt, forKey: .deletedAt)
    }

    public var photos: [JournalAttachment] { attachments.filter { $0.kind == .photo }.sorted { $0.sortOrder < $1.sortOrder } }
    public var audioNotes: [JournalAttachment] { attachments.filter { $0.kind == .audio }.sorted { $0.sortOrder < $1.sortOrder } }
    public var firstPhoto: JournalAttachment? { photos.first }

    public var isBlank: Bool {
        title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            attachments.isEmpty &&
            tags.isEmpty &&
            people.isEmpty &&
            mood == .none &&
            placeName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public var hasContent: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
            !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
            !attachments.isEmpty
    }

    public static func calculateWordCount(_ text: String) -> Int {
        Md.wordCount(text)
    }

    public static func calculateWordCount(title: String, body: String) -> Int {
        Md.wordCount(title + "\n" + body)
    }

    public var preview: String {
        Md.preview(body, max: 220)
    }
}

// MARK: - Habits

public enum HabitType: Int, Codable, Sendable, Hashable {
    case yesNo = 0
    case numeric = 1
}

public enum FrequencyType: Int, Codable, Sendable, Hashable {
    case everyDay = 0
    case specificDays = 1
    case daysPerWeek = 2
}

public struct Habit: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var description: String
    public var color: Int64
    public var icon: String
    public var type: HabitType
    public var targetValue: Double
    public var unit: String
    public var frequencyType: FrequencyType
    /// Bitmask for days of week: Mon=1, Tue=2, Wed=4, Thu=8, Fri=16, Sat=32, Sun=64. 127 = every day.
    public var daysOfWeek: Int
    public var targetDaysPerWeek: Int
    /// Optional "HH:mm" reminder time.
    public var reminderTime: String?
    public var archived: Bool
    public var sortOrder: Int
    public var createdAt: Int64
    /// Filled in from the journal: a yes/no habit is checked off by writing an entry, a numeric one counts the words written that day.
    public var journalLinked: Bool

    public init(
        id: String = UUID().uuidString,
        name: String,
        description: String = "",
        color: Int64 = 0xFF2E7D32,
        icon: String = "✓",
        type: HabitType = .yesNo,
        targetValue: Double = 1.0,
        unit: String = "",
        frequencyType: FrequencyType = .everyDay,
        daysOfWeek: Int = 127,
        targetDaysPerWeek: Int = 7,
        reminderTime: String? = nil,
        archived: Bool = false,
        sortOrder: Int = 0,
        createdAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
        journalLinked: Bool = false
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.color = color
        self.icon = icon
        self.type = type
        self.targetValue = targetValue
        self.unit = unit
        self.frequencyType = frequencyType
        self.daysOfWeek = daysOfWeek
        self.targetDaysPerWeek = targetDaysPerWeek
        self.reminderTime = reminderTime
        self.archived = archived
        self.sortOrder = sortOrder
        self.createdAt = createdAt
        self.journalLinked = journalLinked
    }

    enum CodingKeys: String, CodingKey {
        case id, name, description, color, icon, type, targetValue, unit
        case frequencyType, daysOfWeek, targetDaysPerWeek, reminderTime
        case archived, sortOrder, createdAt, journalLinked
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = c.value(.name, or: "Habit")
        description = c.value(.description, or: "")
        color = c.value(.color, or: 0xFF2E7D32)
        icon = c.value(.icon, or: "✓")
        type = c.value(.type, or: HabitType.yesNo)
        targetValue = c.value(.targetValue, or: 1.0)
        unit = c.value(.unit, or: "")
        frequencyType = c.value(.frequencyType, or: FrequencyType.everyDay)
        daysOfWeek = c.value(.daysOfWeek, or: 127)
        targetDaysPerWeek = c.value(.targetDaysPerWeek, or: 7)
        reminderTime = c.optional(.reminderTime)
        archived = c.value(.archived, or: false)
        sortOrder = c.value(.sortOrder, or: 0)
        createdAt = c.value(.createdAt, or: 0)
        journalLinked = c.value(.journalLinked, or: false)
    }
}

public struct HabitRecord: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: String { "\(habitId)_\(dayEpoch)" }
    public var habitId: String
    public var dayEpoch: Int64
    public var value: Double
    public var completed: Bool
    public var notes: String
    public var updatedAt: Int64

    public init(
        habitId: String,
        dayEpoch: Int64,
        value: Double = 1.0,
        completed: Bool = true,
        notes: String = "",
        updatedAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) {
        self.habitId = habitId
        self.dayEpoch = dayEpoch
        self.value = value
        self.completed = completed
        self.notes = notes
        self.updatedAt = updatedAt
    }

    enum CodingKeys: String, CodingKey {
        case habitId, dayEpoch, value, completed, notes, updatedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        habitId = try c.decode(String.self, forKey: .habitId)
        dayEpoch = try c.decode(Int64.self, forKey: .dayEpoch)
        guard EpochDay.isSane(dayEpoch) else {
            throw DecodingError.dataCorruptedError(forKey: .dayEpoch, in: c, debugDescription: "No such day")
        }
        value = c.value(.value, or: 1.0)
        completed = c.value(.completed, or: true)
        notes = c.value(.notes, or: "")
        updatedAt = c.value(.updatedAt, or: 0)
    }
}

// MARK: - Templates

public struct JournalTemplate: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var title: String
    public var body: String
    public var tags: [String]
    public var sortOrder: Int
    public var builtIn: Bool

    public init(
        id: String = UUID().uuidString,
        name: String,
        title: String,
        body: String,
        tags: [String] = [],
        sortOrder: Int = 0,
        builtIn: Bool = false
    ) {
        self.id = id
        self.name = name
        self.title = title
        self.body = body
        self.tags = tags
        self.sortOrder = sortOrder
        self.builtIn = builtIn
    }

    enum CodingKeys: String, CodingKey {
        case id, name, title, body, tags, sortOrder, builtIn
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = c.value(.name, or: "Template")
        title = c.value(.title, or: "")
        body = c.value(.body, or: "")
        tags = c.value(.tags, or: [])
        sortOrder = c.value(.sortOrder, or: 0)
        builtIn = c.value(.builtIn, or: false)
    }
}

// MARK: - Filters

public struct EntryFilter: Equatable, Sendable {
    public var moods: Set<Mood> = []
    public var starredOnly: Bool = false
    public var withPhotos: Bool = false
    public var fromDay: Int64? = nil
    public var toDay: Int64? = nil
    public var tags: Set<String> = []
    public var people: Set<String> = []

    public init(
        moods: Set<Mood> = [],
        starredOnly: Bool = false,
        withPhotos: Bool = false,
        fromDay: Int64? = nil,
        toDay: Int64? = nil,
        tags: Set<String> = [],
        people: Set<String> = []
    ) {
        self.moods = moods
        self.starredOnly = starredOnly
        self.withPhotos = withPhotos
        self.fromDay = fromDay
        self.toDay = toDay
        self.tags = tags
        self.people = people
    }

    public var activeCount: Int {
        var n = 0
        if !moods.isEmpty { n += 1 }
        if starredOnly { n += 1 }
        if withPhotos { n += 1 }
        if fromDay != nil || toDay != nil { n += 1 }
        n += tags.count
        n += people.count
        return n
    }

    public var isFiltering: Bool { activeCount > 0 }

    public func matches(_ entry: JournalEntry, query: String = "") -> Bool {
        if !moods.isEmpty && !moods.contains(entry.mood) { return false }
        if starredOnly && !entry.starred { return false }
        if withPhotos && entry.photos.isEmpty { return false }
        if let f = fromDay, entry.dayEpoch < f { return false }
        if let t = toDay, entry.dayEpoch > t { return false }
        if !tags.isEmpty {
            let entryTags = Set(entry.tags.map { $0.lowercased() })
            for t in tags {
                if !entryTags.contains(t.lowercased()) { return false }
            }
        }
        if !people.isEmpty {
            let entryPeople = Set(entry.people.map { $0.lowercased() })
            for p in people {
                if !entryPeople.contains(p.lowercased()) { return false }
            }
        }
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !q.isEmpty {
            let haystack = (
                entry.title + " " + entry.body + " " +
                entry.tags.joined(separator: " ") + " " +
                entry.people.joined(separator: " ") + " " +
                entry.placeName
            ).lowercased()
            let tokens = Self.parseSearchTerms(q)
            for token in tokens {
                if !haystack.contains(token.lowercased()) { return false }
            }
        }
        return true
    }

    /// Splits query into quoted phrases and individual words (matches Android search semantics).
    public static func parseSearchTerms(_ raw: String) -> [String] {
        var terms: [String] = []
        var current = ""
        var inQuotes = false
        for ch in raw {
            if ch == "\"" {
                if inQuotes {
                    let trimmed = current.trimmingCharacters(in: .whitespaces)
                    if !trimmed.isEmpty { terms.append(trimmed) }
                    current = ""
                }
                inQuotes.toggle()
            } else if ch.isWhitespace && !inQuotes {
                if !current.isEmpty {
                    terms.append(current)
                    current = ""
                }
            } else {
                current.append(ch)
            }
        }
        let rem = current.trimmingCharacters(in: .whitespaces)
        if !rem.isEmpty { terms.append(rem) }
        return terms
    }
}

// MARK: - Settings Models

public enum ThemeMode: String, Codable, CaseIterable, Sendable {
    case system = "SYSTEM"
    case light = "LIGHT"
    case dark = "DARK"

    public var label: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }
}

public enum TextSize: String, Codable, CaseIterable, Sendable {
    case small = "SMALL"
    case normal = "NORMAL"
    case large = "LARGE"
    case huge = "HUGE"

    public var label: String {
        switch self {
        case .small: return "Small"
        case .normal: return "Normal"
        case .large: return "Large"
        case .huge: return "Extra large"
        }
    }

    public var scale: Double {
        switch self {
        case .small: return 0.9
        case .normal: return 1.0
        case .large: return 1.15
        case .huge: return 1.3
        }
    }
}

public enum LockMode: String, Codable, CaseIterable, Sendable {
    case off = "OFF"
    case device = "DEVICE"
    case pin = "PIN"

    public var label: String {
        switch self {
        case .off: return "Off"
        case .device: return "Device biometrics / passcode"
        case .pin: return "Journal PIN"
        }
    }
}

public enum LockTimeout: String, Codable, CaseIterable, Sendable {
    case immediately = "IMMEDIATELY"
    case oneMin = "ONE_MIN"
    case fiveMin = "FIVE_MIN"
    case thirtyMin = "THIRTY_MIN"

    public var label: String {
        switch self {
        case .immediately: return "Immediately"
        case .oneMin: return "After 1 minute"
        case .fiveMin: return "After 5 minutes"
        case .thirtyMin: return "After 30 minutes"
        }
    }

    public var seconds: Int {
        switch self {
        case .immediately: return 0
        case .oneMin: return 60
        case .fiveMin: return 300
        case .thirtyMin: return 1800
        }
    }
}

public enum AutoBackup: String, Codable, CaseIterable, Sendable {
    case off = "OFF"
    case afterWriting = "AFTER_WRITING"
    case daily = "DAILY"
    case weekly = "WEEKLY"

    public var label: String {
        switch self {
        case .off: return "Off"
        case .afterWriting: return "Soon after I write"
        case .daily: return "Daily"
        case .weekly: return "Weekly"
        }
    }
}

public struct AppSettings: Codable, Equatable, Sendable {
    public var theme: ThemeMode = .system
    public var textSize: TextSize = .normal
    public var serif: Bool = true
    public var defaultJournalId: String = ""
    /// 0 = locale default, 1 = Monday ... 7 = Sunday.
    public var weekStart: Int = 0
    public var showPrompts: Bool = true
    public var weatherLookup: Bool = false

    public var lockMode: LockMode = .off
    public var lockBiometric: Bool = true
    public var lockTimeout: LockTimeout = .oneMin
    public var secureScreen: Bool = false

    public var reminderEnabled: Bool = false
    public var reminderHour: Int = 20
    public var reminderMinute: Int = 0
    /// Bitmask Mon=1..Sun=64. 127 = every day.
    public var reminderDays: Int = 127
    public var reminderSkipIfWritten: Bool = true

    public var backupNudgeDismissed: Bool = false

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        theme = c.value(.theme, or: ThemeMode.system)
        textSize = c.value(.textSize, or: TextSize.normal)
        serif = c.value(.serif, or: true)
        defaultJournalId = c.value(.defaultJournalId, or: "")
        weekStart = min(max(c.value(.weekStart, or: 0), 0), 7)
        showPrompts = c.value(.showPrompts, or: true)
        weatherLookup = c.value(.weatherLookup, or: false)
        lockMode = c.value(.lockMode, or: LockMode.off)
        lockBiometric = c.value(.lockBiometric, or: true)
        lockTimeout = c.value(.lockTimeout, or: LockTimeout.oneMin)
        secureScreen = c.value(.secureScreen, or: false)
        reminderEnabled = c.value(.reminderEnabled, or: false)
        reminderHour = min(max(c.value(.reminderHour, or: 20), 0), 23)
        reminderMinute = min(max(c.value(.reminderMinute, or: 0), 0), 59)
        reminderDays = c.value(.reminderDays, or: 127)
        reminderSkipIfWritten = c.value(.reminderSkipIfWritten, or: true)
        backupNudgeDismissed = c.value(.backupNudgeDismissed, or: false)
    }

    /// Effective week start day as ISO weekday (1 = Monday ... 7 = Sunday).
    public var effectiveWeekStartIso: Int {
        if (1...7).contains(weekStart) { return weekStart }
        // Calendar.current.firstWeekday: 1 = Sunday, 2 = Monday, ..., 7 = Saturday
        let calFirst = Calendar.current.firstWeekday
        return calFirst == 1 ? 7 : calFirst - 1
    }
}

public struct FolderTarget: Codable, Equatable, Sendable {
    public var enabled: Bool = false
    public var path: String = ""
    public var label: String = ""
    /// What the phone needs to open the folder again after a restart. The path alone is not enough outside the app.
    public var bookmark: Data? = nil
    public var lastAt: Int64 = 0
    public var lastOk: Bool = true
    public var lastMessage: String = ""
    /// What was in the last backup that worked, to see whether anything is new.
    public var lastFingerprint: String = ""

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = c.value(.enabled, or: false)
        path = c.value(.path, or: "")
        label = c.value(.label, or: "")
        bookmark = c.optional(.bookmark)
        lastAt = c.value(.lastAt, or: 0)
        lastOk = c.value(.lastOk, or: true)
        lastMessage = c.value(.lastMessage, or: "")
        lastFingerprint = c.value(.lastFingerprint, or: "")
    }

    public var isConfigured: Bool { bookmark != nil || !path.trimmingCharacters(in: .whitespaces).isEmpty }
    public var isActive: Bool { enabled && isConfigured }
}

public struct WebDavTarget: Codable, Equatable, Sendable {
    public var enabled: Bool = false
    public var url: String = ""
    public var user: String = ""
    public var folder: String = "Journal"
    /// SHA-256 fingerprint (colon-separated hex) of a self-signed certificate explicitly trusted by the user.
    public var trustedCertSha256: String = ""
    public var lastAt: Int64 = 0
    public var lastOk: Bool = true
    public var lastMessage: String = ""
    /// What was in the last backup that worked, to see whether anything is new.
    public var lastFingerprint: String = ""

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = c.value(.enabled, or: false)
        url = c.value(.url, or: "")
        user = c.value(.user, or: "")
        folder = c.value(.folder, or: "Journal")
        trustedCertSha256 = c.value(.trustedCertSha256, or: "")
        lastAt = c.value(.lastAt, or: 0)
        lastOk = c.value(.lastOk, or: true)
        lastMessage = c.value(.lastMessage, or: "")
        lastFingerprint = c.value(.lastFingerprint, or: "")
    }

    public var isConfigured: Bool { !url.trimmingCharacters(in: .whitespaces).isEmpty }
    public var isActive: Bool { enabled && isConfigured }
}

public struct BackupSettings: Codable, Equatable, Sendable {
    public var folder: FolderTarget = FolderTarget()
    public var webDav: WebDavTarget = WebDavTarget()
    public var auto: AutoBackup = .off
    public var wifiOnly: Bool = true
    public var keepLast: Int = 7
    public var includeMedia: Bool = true
    public var encrypt: Bool = false

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        folder = c.value(.folder, or: FolderTarget())
        webDav = c.value(.webDav, or: WebDavTarget())
        auto = c.value(.auto, or: AutoBackup.off)
        wifiOnly = c.value(.wifiOnly, or: true)
        keepLast = min(max(c.value(.keepLast, or: 7), 1), 365)
        includeMedia = c.value(.includeMedia, or: true)
        encrypt = c.value(.encrypt, or: false)
    }

    public var anyActive: Bool { folder.isActive || webDav.isActive }

    public var summaryDescription: String {
        var parts: [String] = []
        if webDav.isActive { parts.append("NAS (WebDAV)") }
        if folder.isActive { parts.append(folder.label.isEmpty ? "Folder" : folder.label) }
        if parts.isEmpty { return "Not set up" }
        return parts.joined(separator: " & ") + (encrypt ? " • Encrypted" : "")
    }
}
