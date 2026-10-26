import Foundation
import SwiftUI
import Combine
#if canImport(JournalKit)
import JournalKit
#endif

public final class AppState: ObservableObject {
    @Published public var repository: JournalRepository
    @Published public var selectedNotebookId: String? = nil
    @Published public var showingEditor: Bool = false
    @Published public var editingEntry: JournalEntry? = nil
    @Published public var selectedTemplate: JournalTemplate? = nil

    public init(repository: JournalRepository = JournalRepository(baseDirectory: JournalRepository.defaultLocation())) {
        self.repository = repository
        self.selectedNotebookId = repository.activeNotebookId
    }

    public var notebooks: [JournalNotebook] { repository.notebooks }
    public var entries: [JournalEntry] { repository.entries.filter { $0.deletedAt == nil } }
    public var habits: [Habit] { repository.habits }
    public var habitRecords: [HabitRecord] { repository.habitRecords }
    public var templates: [JournalTemplate] { repository.templates }

    public var filteredEntries: [JournalEntry] {
        if let nbId = selectedNotebookId {
            return entries.filter { $0.journalId == nbId }
        }
        return entries
    }

    public func refresh() {
        objectWillChange.send()
    }

    public func selectNotebook(id: String?) {
        selectedNotebookId = id
        repository.setActiveNotebook(id: id)
        refresh()
    }

    public func saveEntry(_ entry: JournalEntry) {
        repository.saveEntry(entry)
        refresh()
    }

    public func deleteEntry(id: String) {
        repository.deleteEntry(id: id)
        refresh()
    }

    public func toggleHabit(habitId: String, dayEpoch: Int64) {
        repository.toggleHabit(habitId: habitId, dayEpoch: dayEpoch)
        refresh()
    }
}
