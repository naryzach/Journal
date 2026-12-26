import Foundation
import SwiftUI
import UIKit
#if canImport(JournalKit)
import JournalKit
#endif

public struct EditorLaunchRequest: Identifiable, Equatable {
    public let id = UUID()
    public let entry: JournalEntry?
    public let journalId: String?
    public let dayEpoch: Int64?
    public let prompt: String?
    public let template: JournalTemplate?

    public init(
        entry: JournalEntry? = nil,
        journalId: String? = nil,
        dayEpoch: Int64? = nil,
        prompt: String? = nil,
        template: JournalTemplate? = nil
    ) {
        self.entry = entry
        self.journalId = journalId
        self.dayEpoch = dayEpoch
        self.prompt = prompt
        self.template = template
    }
}

public enum AppTab: Int, Hashable {
    case journal = 0
    case calendar = 1
    case habits = 2
    case insights = 3
    case more = 4
}

@MainActor
public final class AppState: ObservableObject {
    public let repository: JournalRepository
    public let lockManager: AppLockManager
    public let backupService: BackupService

    @Published public var selectedTab: AppTab = .journal
    @Published public var selectedNotebookId: String? = nil { didSet { found = nil } }
    @Published public var searchQuery: String = "" { didSet { found = nil } }
    @Published public var filter: EntryFilter = EntryFilter() { didSet { found = nil } }
    @Published public var editorRequest: EditorLaunchRequest? = nil
    @Published public var settings: AppSettings
    @Published public var backupSettings: BackupSettings
    @Published public var habitBannerMessage: String? = nil
    @Published public var undoTrashIds: [String]? = nil
    @Published public var dailyPrompt: String
    /// Changes at midnight, also while the app is open.
    @Published public private(set) var today: Int64 = EpochDay.today()
    /// Something is wrong with the file the journal is kept in.
    @Published public var dataProblem: DataFile.Problem?

    private let reminders = ReminderManager()
    private var watching: [NSObjectProtocol] = []

    private var habitBannerTask: Task<Void, Never>?
    private var undoToastTask: Task<Void, Never>?

    public init(repository: JournalRepository = JournalRepository(baseDirectory: JournalRepository.defaultLocation(), saveDelay: 0.4)) {
        self.repository = repository
        lockManager = AppLockManager(settings: { [weak repository] in repository?.appSettings ?? AppSettings() })
        backupService = BackupService(repository: repository)
        settings = repository.appSettings
        backupSettings = repository.backupSettings
        dailyPrompt = Prompts.forDay(EpochDay.today())
        selectedNotebookId = repository.activeNotebookId
        backupService.onFinished = { [weak self] in self?.refresh() }
        lockManager.cover = { [weak self] in
            guard let self else { return AnyView(EmptyView()) }
            return AnyView(LockCover().environmentObject(self).environmentObject(self.lockManager))
        }
        repository.dataFile.onProblem { [weak self] problem in
            DispatchQueue.main.async { self?.dataProblem = problem }
        }
        for name in [Notification.Name.NSCalendarDayChanged, UIApplication.significantTimeChangeNotification, NSLocale.currentLocaleDidChangeNotification] {
            watching.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.checkDay() }
            })
        }
        BackupService.clearShared()
    }

    // MARK: - Coming and going

    public func phaseChanged(_ phase: ScenePhase) {
        lockManager.phaseChanged(phase)
        switch phase {
        case .active:
            checkDay()
            planReminders()
            backupService.backUpIfDue()
        case .background:
            // iOS may end the app at any time once it is off the screen, so everything has to be on disk by then.
            repository.flush()
            backupService.backUpIfDue()
        default:
            break
        }
    }

    private func checkDay() {
        // The user may have switched between 12 and 24 hours, too.
        JournalFmt.localeChanged()
        let now = EpochDay.today()
        if now != today {
            today = now
            dailyPrompt = Prompts.forDay(now)
            repository.purgeExpiredTrash()
            planReminders()
        }
        refresh()
    }

    /// - Parameter asking: the user has just set a reminder, so they expect to be asked for permission.
    private func planReminders(asking: Bool = false) {
        let wroteToday = !(entriesByDay[today] ?? []).isEmpty
        let plan = ReminderPlan.make(settings: settings, habits: activeHabits, wroteToday: wroteToday, today: today)
        reminders.apply(plan, asking: asking && !plan.isEmpty)
    }

    // MARK: - Derived Collections

    /// Worked out once per change, however often the screens ask.
    private var known: [String: Any] = [:]
    private var found: [JournalEntry]?

    func once<T>(_ name: String, _ make: () -> T) -> T {
        if let value = known[name] as? T { return value }
        let value = make()
        known[name] = value
        return value
    }

    public var notebooks: [JournalNotebook] { once("notebooks") { repository.notebooks.sorted { $0.sortOrder < $1.sortOrder } } }
    public var activeEntries: [JournalEntry] {
        once("active") { repository.entries.filter { $0.deletedAt == nil }.sorted { $0.createdAt > $1.createdAt } }
    }
    public var trashedEntries: [JournalEntry] {
        once("trashed") { repository.entries.filter { $0.deletedAt != nil }.sorted { ($0.deletedAt ?? 0) > ($1.deletedAt ?? 0) } }
    }
    /// The newest first on each day.
    public var entriesByDay: [Int64: [JournalEntry]] { once("byDay") { Dictionary(grouping: activeEntries, by: \.dayEpoch) } }
    public var habits: [Habit] { once("habits") { repository.habits.sorted { $0.sortOrder < $1.sortOrder } } }
    public var activeHabits: [Habit] { habits.filter { !$0.archived } }
    public var archivedHabits: [Habit] { habits.filter(\.archived) }
    public var habitRecords: [HabitRecord] { once("records") { repository.habitRecords } }
    public var customTemplates: [JournalTemplate] { repository.templates.sorted { $0.sortOrder < $1.sortOrder } }
    public var allTemplates: [JournalTemplate] { repository.allTemplates }

    public var filteredEntries: [JournalEntry] {
        if let found { return found }
        let entries = activeEntries.filter { entry in
            if let nbId = selectedNotebookId, entry.journalId != nbId { return false }
            return filter.matches(entry, query: searchQuery)
        }
        found = entries
        return entries
    }

    private var stats: JournalStats { once("stats") { JournalAnalytics.computeStats(entries: activeEntries) } }
    public var tagCounts: [(tag: String, count: Int)] { stats.topTags }
    public var peopleCounts: [(person: String, count: Int)] { stats.topPeople }
    public var onThisDay: [JournalEntry] { once("onThisDay") { repository.onThisDayEntries(todayEpoch: today) } }

    public var defaultJournalId: String {
        if !settings.defaultJournalId.isEmpty, notebooks.contains(where: { $0.id == settings.defaultJournalId }) {
            return settings.defaultJournalId
        }
        return selectedNotebookId ?? notebooks.first?.id ?? "personal"
    }

    public func notebook(for id: String) -> JournalNotebook? {
        notebooks.first { $0.id == id }
    }

    public func mediaURL(for fileName: String) -> URL {
        repository.mediaURL(for: fileName)
    }

    /// To be called after every change of the data.
    public func refresh() {
        known = [:]
        found = nil
        if settings != repository.appSettings { settings = repository.appSettings }
        if backupSettings != repository.backupSettings { backupSettings = repository.backupSettings }
        // A journal that is gone, after an import for example, must not hide all entries.
        if let id = selectedNotebookId, !repository.notebooks.contains(where: { $0.id == id }) { selectedNotebookId = nil }
        objectWillChange.send()
    }

    // MARK: - Navigation & Prompts

    public func openNewEntry(journalId: String? = nil, dayEpoch: Int64? = nil, prompt: String? = nil, template: JournalTemplate? = nil) {
        editorRequest = EditorLaunchRequest(
            entry: nil,
            journalId: journalId ?? defaultJournalId,
            dayEpoch: dayEpoch,
            prompt: prompt,
            template: template
        )
    }

    public func openEditor(for entry: JournalEntry) {
        editorRequest = EditorLaunchRequest(entry: entry)
    }

    public func cyclePrompt() {
        dailyPrompt = Prompts.random(not: dailyPrompt)
    }

    // MARK: - Entries Actions

    public func selectNotebook(id: String?) {
        selectedNotebookId = id
        repository.setActiveNotebook(id: id)
        refresh()
    }

    @discardableResult
    public func saveEntry(_ entry: JournalEntry) -> [Habit] {
        let newlyCompleted = repository.saveEntry(entry)
        if let first = newlyCompleted.first {
            showHabitCompletedBanner(first)
        }
        refresh()
        planReminders()
        return newlyCompleted
    }

    public func showHabitCompletedBanner(_ habit: Habit) {
        let icon = habit.icon.trimmingCharacters(in: .whitespaces).isEmpty ? "✓" : habit.icon
        habitBannerMessage = "\(icon) \(habit.name) is done for today"
        habitBannerTask?.cancel()
        habitBannerTask = Task {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            if !Task.isCancelled {
                self.habitBannerMessage = nil
            }
        }
    }

    public func toggleTask(entryId: String, line: Int) {
        let completed = repository.toggleTask(entryId: entryId, line: line)
        if let first = completed.first { showHabitCompletedBanner(first) }
        refresh()
    }

    public func toggleStar(entryId: String) {
        repository.toggleStar(entryId: entryId)
        refresh()
    }

    public func moveEntries(ids: [String], toJournalId: String) {
        repository.moveEntries(ids: ids, toJournalId: toJournalId)
        refresh()
    }

    public func duplicateEntry(id: String) -> JournalEntry? {
        let dup = repository.duplicateEntry(id: id)
        refresh()
        return dup
    }

    public func trashEntries(ids: [String]) {
        guard !ids.isEmpty else { return }
        repository.trashEntries(ids: ids)
        undoTrashIds = ids
        undoToastTask?.cancel()
        undoToastTask = Task {
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            if !Task.isCancelled {
                self.undoTrashIds = nil
            }
        }
        refresh()
    }

    public func undoLastTrash() {
        guard let ids = undoTrashIds else { return }
        undoTrashIds = nil
        undoToastTask?.cancel()
        repository.restoreEntries(ids: ids)
        refresh()
    }

    public func restoreEntries(ids: [String]) {
        repository.restoreEntries(ids: ids)
        refresh()
    }

    public func permanentlyDeleteEntries(ids: [String]) {
        repository.permanentlyDeleteEntries(ids: ids)
        refresh()
    }

    public func emptyTrash() {
        repository.emptyTrash()
        refresh()
    }

    // MARK: - Notebooks, Tags, People, Templates

    public func saveNotebook(_ nb: JournalNotebook) {
        repository.saveNotebook(nb)
        refresh()
    }

    public func deleteNotebook(id: String) {
        repository.deleteNotebook(id: id)
        if selectedNotebookId == id { selectedNotebookId = nil }
        refresh()
    }

    public func renameTag(from old: String, to new: String) {
        repository.renameTag(from: old, to: new)
        refresh()
    }

    public func deleteTag(_ tag: String) {
        repository.deleteTag(tag)
        refresh()
    }

    public func renamePerson(from old: String, to new: String) {
        repository.renamePerson(from: old, to: new)
        refresh()
    }

    public func deletePerson(_ person: String) {
        repository.deletePerson(person)
        refresh()
    }

    public func saveTemplate(_ template: JournalTemplate) {
        repository.saveTemplate(template)
        refresh()
    }

    public func deleteTemplate(id: String) {
        repository.deleteTemplate(id: id)
        refresh()
    }

    // MARK: - Habits

    public func habitProgress(forDay dayEpoch: Int64, includeArchived: Bool = false) -> [HabitProgress] {
        once("progress \(dayEpoch) \(includeArchived)") {
            repository.habitProgress(forDay: dayEpoch, todayEpoch: today, includeArchived: includeArchived)
        }
    }

    public func toggleHabit(habitId: String, dayEpoch: Int64) {
        repository.toggleHabit(habitId: habitId, dayEpoch: dayEpoch)
        refresh()
    }

    public func incrementHabit(habitId: String, dayEpoch: Int64, delta: Double) {
        repository.incrementHabit(habitId: habitId, dayEpoch: dayEpoch, delta: delta)
        refresh()
    }

    public func setHabitValue(habitId: String, dayEpoch: Int64, value: Double, notes: String) {
        repository.setHabitValue(habitId: habitId, dayEpoch: dayEpoch, value: value, notes: notes)
        refresh()
    }

    public func saveHabit(_ habit: Habit) {
        repository.saveHabit(habit)
        refresh()
        planReminders(asking: habit.reminderTime != nil)
    }

    public func archiveHabit(id: String, archived: Bool) {
        repository.archiveHabit(id: id, archived: archived)
        refresh()
        planReminders()
    }

    public func deleteHabit(id: String) {
        repository.deleteHabit(id: id)
        refresh()
        planReminders()
    }

    // MARK: - Settings

    public func updateSettings(_ transform: (inout AppSettings) -> Void) {
        let wasOn = settings.reminderEnabled
        repository.updateSettings(transform)
        refresh()
        planReminders(asking: settings.reminderEnabled && !wasOn)
    }

    public func updateBackupSettings(_ transform: (inout BackupSettings) -> Void) {
        repository.updateBackupSettings(transform)
        refresh()
    }
}
