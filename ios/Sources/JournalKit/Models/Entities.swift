import Foundation

public struct JournalNotebook: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var color: Int64
    public var sortOrder: Int
    public var createdAt: Int64

    public init(
        id: String = UUID().uuidString,
        name: String,
        color: Int64 = 0xFF3B82C4,
        sortOrder: Int = 0,
        createdAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) {
        self.id = id
        self.name = name
        self.color = color
        self.sortOrder = sortOrder
        self.createdAt = createdAt
    }
}

public enum Mood: Int, Codable, CaseIterable, Sendable {
    case none = 0
    case awful = 1
    case bad = 2
    case okay = 3
    case good = 4
    case great = 5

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

    public var emoji: String {
        switch self {
        case .none: return ""
        case .awful: return "😫"
        case .bad: return "🙁"
        case .okay: return "😐"
        case .good: return "🙂"
        case .great: return "😄"
        }
    }
}

public struct JournalEntry: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: String
    public var journalId: String
    public var title: String
    public var body: String
    public var createdAt: Int64
    public var dayEpoch: Int64
    public var hour: Int
    public var mood: Mood
    public var starred: Bool
    public var wordCount: Int
    public var placeName: String
    public var weather: String
    public var tags: [String]
    public var people: [String]
    public var photoFileNames: [String]
    public var deletedAt: Int64?

    public init(
        id: String = UUID().uuidString,
        journalId: String,
        title: String = "",
        body: String = "",
        createdAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
        dayEpoch: Int64 = Int64(Date().timeIntervalSince1970 / 86400),
        hour: Int = Calendar.current.component(.hour, from: Date()),
        mood: Mood = .none,
        starred: Bool = false,
        wordCount: Int = 0,
        placeName: String = "",
        weather: String = "",
        tags: [String] = [],
        people: [String] = [],
        photoFileNames: [String] = [],
        deletedAt: Int64? = nil
    ) {
        self.id = id
        self.journalId = journalId
        self.title = title
        self.body = body
        self.createdAt = createdAt
        self.dayEpoch = dayEpoch
        self.hour = hour
        self.mood = mood
        self.starred = starred
        self.wordCount = wordCount == 0 ? Self.calculateWordCount(body) : wordCount
        self.placeName = placeName
        self.weather = weather
        self.tags = tags
        self.people = people
        self.photoFileNames = photoFileNames
        self.deletedAt = deletedAt
    }

    public static func calculateWordCount(_ text: String) -> Int {
        let words = text.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }
        return words.count
    }

    public var preview: String {
        let lines = body.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return lines.first ?? ""
    }
}

public enum HabitType: Int, Codable, Sendable {
    case yesNo = 0
    case numeric = 1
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
    public var archived: Bool
    public var sortOrder: Int
    public var createdAt: Int64

    public init(
        id: String = UUID().uuidString,
        name: String,
        description: String = "",
        color: Int64 = 0xFF33B24A,
        icon: String = "checkmark.circle",
        type: HabitType = .yesNo,
        targetValue: Double = 1.0,
        unit: String = "",
        archived: Bool = false,
        sortOrder: Int = 0,
        createdAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.color = color
        self.icon = icon
        self.type = type
        self.targetValue = targetValue
        self.unit = unit
        self.archived = archived
        self.sortOrder = sortOrder
        self.createdAt = createdAt
    }
}

public struct HabitRecord: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: String { "\(habitId)_\(dayEpoch)" }
    public var habitId: String
    public var dayEpoch: Int64
    public var value: Double
    public var completed: Bool
    public var notes: String

    public init(habitId: String, dayEpoch: Int64, value: Double = 1.0, completed: Bool = true, notes: String = "") {
        self.habitId = habitId
        self.dayEpoch = dayEpoch
        self.value = value
        self.completed = completed
        self.notes = notes
    }
}

public struct JournalTemplate: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var title: String
    public var body: String
    public var tags: [String]
    public var sortOrder: Int

    public init(
        id: String = UUID().uuidString,
        name: String,
        title: String,
        body: String,
        tags: [String] = [],
        sortOrder: Int = 0
    ) {
        self.id = id
        self.name = name
        self.title = title
        self.body = body
        self.tags = tags
        self.sortOrder = sortOrder
    }
}
