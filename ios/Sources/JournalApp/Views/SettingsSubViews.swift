import SwiftUI
#if canImport(JournalKit)
import JournalKit
#endif

// MARK: - Asking first

/// Something that can't be taken back.
struct Question {
    let title: String
    let message: String
    let button: String
    let action: () -> Void
}

extension View {
    func asks(_ question: Binding<Question?>) -> some View {
        alert(
            question.wrappedValue?.title ?? "",
            isPresented: Binding(get: { question.wrappedValue != nil }, set: { if !$0 { question.wrappedValue = nil } }),
            presenting: question.wrappedValue
        ) { asked in
            Button(asked.button, role: .destructive, action: asked.action)
            Button("Cancel", role: .cancel) {}
        } message: { Text($0.message) }
    }
}

// MARK: - 1. Journals CRUD

public struct JournalsSettingsView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.journalPalette) private var palette

    @State private var editingNotebook: JournalNotebook? = nil
    @State private var showingNew = false
    @State private var question: Question? = nil

    public var body: some View {
        let counts = appState.once("entries per journal") { Dictionary(grouping: appState.activeEntries, by: \.journalId).mapValues(\.count) }
        List {
          Section {
            ForEach(appState.notebooks) { nb in
                let count = counts[nb.id] ?? 0
                HStack(spacing: 12) {
                    ColorDot(color: Color(argb: nb.color), size: 14)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(nb.name)
                            .font(.body.weight(.medium))
                            .foregroundStyle(palette.onSurface)
                        Text(JournalFmt.count(count, "entry"))
                            .font(.caption)
                            .foregroundStyle(palette.onSurfaceVariant)
                    }
                    Spacer()
                    Button("Edit") { editingNotebook = nb }
                        .buttonStyle(.borderless)
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityLabel("Edit \(nb.name)")
                }
                .swipeActions {
                    if appState.notebooks.count > 1 {
                        Button { askToDelete(nb) } label: { Label("Delete", systemImage: "trash") }
                            .tint(palette.error)
                    }
                }
            }
            .listRowBackground(palette.surfaceContainer)
          } footer: {
              if appState.notebooks.count > 1 { Text("Swipe a journal to the left to delete it.") }
          }
        }
        .asks($question)
        .scrollContentBackground(.hidden)
        .background(palette.background.ignoresSafeArea())
        .navigationTitle("Journals")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button { showingNew = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel("New journal")
            }
        }
        .sheet(isPresented: $showingNew) {
            NotebookEditorSheet(notebook: nil) { nb in
                appState.saveNotebook(nb)
                showingNew = false
            }
            .journalTheme(appState.settings)
        }
        .sheet(item: $editingNotebook) { nb in
            NotebookEditorSheet(notebook: nb) { updated in
                appState.saveNotebook(updated)
                editingNotebook = nil
            }
            .journalTheme(appState.settings)
        }
    }
}

extension JournalsSettingsView {
    private func askToDelete(_ nb: JournalNotebook) {
        // Those in the trash move, too.
        let count = appState.repository.entries.filter { $0.journalId == nb.id }.count
        let heir = appState.notebooks.first { $0.id != nb.id }?.name ?? ""
        question = Question(
            title: "Delete \(nb.name)?",
            message: count == 0 ? "There are no entries in it." : "Its entries are kept. They move to \(heir).",
            button: "Delete"
        ) { appState.deleteNotebook(id: nb.id) }
    }
}

private struct NotebookEditorSheet: View {
    @Environment(\.journalPalette) private var palette
    @Environment(\.dismiss) private var dismiss
    let notebook: JournalNotebook?
    let onSave: (JournalNotebook) -> Void

    @State private var name: String
    @State private var color: Int64

    init(notebook: JournalNotebook?, onSave: @escaping (JournalNotebook) -> Void) {
        self.notebook = notebook
        self.onSave = onSave
        _name = State(initialValue: notebook?.name ?? "")
        _color = State(initialValue: notebook?.color ?? JournalPalettes.journalColors[0])
    }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section("Name") {
                        TextField("Journal name", text: $name)
                            .accessibilityLabel("Journal name")
                    }
                    Section("Color") {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 4)], spacing: 4) {
                            ForEach(Array(JournalPalettes.journalColors.enumerated()), id: \.element) { index, c in
                                let sel = color == c
                                Button { color = c } label: {
                                    ZStack {
                                        Circle().fill(Color(argb: c)).frame(width: 30, height: 30)
                                        if sel {
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 12, weight: .bold))
                                                .foregroundStyle(.white)
                                                .accessibilityHidden(true)
                                        }
                                    }
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Color \(index + 1)")
                                .accessibilityAddTraits(sel ? .isSelected : [])
                            }
                        }
                    }
                }
                .listRowBackground(palette.surfaceContainer)
            }
            .scrollContentBackground(.hidden)
            .background(palette.background.ignoresSafeArea())
            .navigationTitle(notebook == nil ? "New journal" : "Edit journal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Save") {
                        var nb = notebook ?? JournalNotebook(name: name.trimmingCharacters(in: .whitespaces), color: color)
                        nb.name = name.trimmingCharacters(in: .whitespaces)
                        nb.color = color
                        onSave(nb)
                    }
                    .fontWeight(.semibold)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - 2. People CRUD (Rename / Merge / Remove + Filtered View)

public struct PeopleSettingsView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.journalPalette) private var palette
    @State private var renamingPerson: String? = nil
    @State private var renameText: String = ""
    @State private var question: Question? = nil

    public var body: some View {
        List {
            if appState.peopleCounts.isEmpty {
                EmptyStateView(icon: "person.2", title: "No people yet", message: "Tag people you spent time with in the editor.")
                    .listRowBackground(Color.clear)
            } else {
              Section {
                ForEach(appState.peopleCounts, id: \.person) { item in
                    NavigationLink {
                        FilteredEntriesListView(target: .person(item.person))
                    } label: {
                        CountedRow(count: item.count) { PersonChip(person: item.person) }
                    }
                    .swipeActions {
                        Button {
                            question = Question(
                                title: "Remove \(item.person)?",
                                message: "The name is taken off \(JournalFmt.count(item.count, "entry")). The entries themselves stay.",
                                button: "Remove"
                            ) { appState.deletePerson(item.person) }
                        } label: {
                            Label("Remove", systemImage: "trash")
                        }
                        .tint(palette.error)
                        Button {
                            renamingPerson = item.person
                            renameText = item.person
                        } label: {
                            Label("Rename", systemImage: "pencil")
                        }
                        .tint(palette.primary)
                    }
                }
                .listRowBackground(palette.surfaceContainer)
              } footer: {
                  Text("Swipe a name to the left to rename or remove it.")
              }
            }
        }
        .scrollContentBackground(.hidden)
        .background(palette.background.ignoresSafeArea())
        .navigationTitle("People")
        .alert("Rename or merge person", isPresented: Binding(get: { renamingPerson != nil }, set: { if !$0 { renamingPerson = nil } })) {
            TextField("Name", text: $renameText)
                .autocorrectionDisabled()
            Button("Save") {
                if let old = renamingPerson { appState.renamePerson(from: old, to: renameText) }
                renamingPerson = nil
            }
            Button("Cancel", role: .cancel) { renamingPerson = nil }
        } message: {
            Text("Using an existing name merges both together.")
        }
        .asks($question)
    }
}

private struct CountedRow<Name: View>: View {
    @Environment(\.journalPalette) private var palette
    let count: Int
    @ViewBuilder let name: Name

    var body: some View {
        HStack {
            name
            Spacer()
            Text(JournalFmt.count(count, "entry"))
                .font(.caption)
                .foregroundStyle(palette.onSurfaceVariant)
        }
    }
}

// MARK: - 3. Tags CRUD (Rename / Merge / Remove + Filtered View)

public struct TagsSettingsView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.journalPalette) private var palette
    @State private var renamingTag: String? = nil
    @State private var renameText: String = ""
    @State private var question: Question? = nil

    public var body: some View {
        List {
            if appState.tagCounts.isEmpty {
                EmptyStateView(icon: "tag", title: "No tags yet", message: "Add #tags in the editor to group entries by topic.")
                    .listRowBackground(Color.clear)
            } else {
              Section {
                ForEach(appState.tagCounts, id: \.tag) { item in
                    NavigationLink {
                        FilteredEntriesListView(target: .tag(item.tag))
                    } label: {
                        CountedRow(count: item.count) { TagChip(tag: item.tag) }
                    }
                    .swipeActions {
                        Button {
                            question = Question(
                                title: "Remove #\(item.tag)?",
                                message: "The tag is taken off \(JournalFmt.count(item.count, "entry")). The entries themselves stay.",
                                button: "Remove"
                            ) { appState.deleteTag(item.tag) }
                        } label: {
                            Label("Remove", systemImage: "trash")
                        }
                        .tint(palette.error)
                        Button {
                            renamingTag = item.tag
                            renameText = item.tag
                        } label: {
                            Label("Rename", systemImage: "pencil")
                        }
                        .tint(palette.primary)
                    }
                }
                .listRowBackground(palette.surfaceContainer)
              } footer: {
                  Text("Swipe a tag to the left to rename or remove it.")
              }
            }
        }
        .scrollContentBackground(.hidden)
        .background(palette.background.ignoresSafeArea())
        .navigationTitle("Tags")
        .alert("Rename or merge tag", isPresented: Binding(get: { renamingTag != nil }, set: { if !$0 { renamingTag = nil } })) {
            TextField("Tag name", text: $renameText)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            Button("Save") {
                if let old = renamingTag { appState.renameTag(from: old, to: renameText) }
                renamingTag = nil
            }
            Button("Cancel", role: .cancel) { renamingTag = nil }
        } message: {
            Text("Using an existing tag merges both together.")
        }
        .asks($question)
    }
}

// MARK: - 4. Editable Templates

public struct TemplatesSettingsView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.journalPalette) private var palette

    @State private var showingNew = false
    @State private var editingTemplate: JournalTemplate? = nil
    @State private var question: Question? = nil

    public var body: some View {
        List {
            if !appState.customTemplates.isEmpty {
                Section {
                    ForEach(appState.customTemplates) { t in
                        Button {
                            editingTemplate = t
                        } label: {
                            templateRow(t)
                        }
                        .buttonStyle(.plain)
                        .swipeActions {
                            Button {
                                question = Question(title: "Delete \(t.name)?", message: "Entries that were made with it stay as they are.", button: "Delete") {
                                    appState.deleteTemplate(id: t.id)
                                }
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                            .tint(palette.error)
                        }
                    }
                } header: {
                    Text("Your templates")
                } footer: {
                    Text("Tap one to change it, swipe it to the left to delete it.")
                }
                .listRowBackground(palette.surfaceContainer)
            }

            Section {
                ForEach(Templates.builtIn) { t in
                    Button {
                        appState.openNewEntry(template: t)
                    } label: {
                        templateRow(t)
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text("Built-in templates")
            } footer: {
                Text("Tap one to start an entry with it. In your own templates, {date}, {weekday}, {time} and {year} are filled in for you.")
            }
            .listRowBackground(palette.surfaceContainer)
        }
        .scrollContentBackground(.hidden)
        .background(palette.background.ignoresSafeArea())
        .navigationTitle("Templates")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button { showingNew = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel("New template")
            }
        }
        .asks($question)
        .sheet(isPresented: $showingNew) {
            TemplateEditorSheet(template: nil) { saved in
                appState.saveTemplate(saved)
                showingNew = false
            }
            .journalTheme(appState.settings)
        }
        .sheet(item: $editingTemplate) { t in
            TemplateEditorSheet(template: t) { saved in
                appState.saveTemplate(saved)
                editingTemplate = nil
            }
            .journalTheme(appState.settings)
        }
    }

    private func templateRow(_ t: JournalTemplate) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(t.name)
                .frame(maxWidth: .infinity, alignment: .leading)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(palette.onSurface)
            Text(Md.preview(t.body, max: 90))
                .font(.caption)
                .foregroundStyle(palette.onSurfaceVariant)
                .lineLimit(1)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }
}

private struct TemplateEditorSheet: View {
    @Environment(\.journalPalette) private var palette
    @Environment(\.dismiss) private var dismiss
    let template: JournalTemplate?
    let onSave: (JournalTemplate) -> Void

    @State private var name: String
    @State private var title: String
    @State private var bodyText: String
    @State private var tagsText: String

    init(template: JournalTemplate?, onSave: @escaping (JournalTemplate) -> Void) {
        self.template = template
        self.onSave = onSave
        _name = State(initialValue: template?.name ?? "")
        _title = State(initialValue: template?.title ?? "")
        _bodyText = State(initialValue: template?.body ?? "")
        _tagsText = State(initialValue: template?.tags.joined(separator: ", ") ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section("Template") {
                        TextField("Name", text: $name)
                            .accessibilityLabel("Template name")
                        TextField("Title of the entry, like {weekday}", text: $title)
                            .accessibilityLabel("Title of the entry")
                        TextField("Tags, separated by commas", text: $tagsText)
                            .accessibilityLabel("Tags")
                            .textInputAutocapitalization(.never)
                    }
                    Section("Text (Markdown)") {
                        TextEditor(text: $bodyText)
                            .accessibilityLabel("Text")
                            .frame(minHeight: 160)
                    }
                }
                .listRowBackground(palette.surfaceContainer)
            }
            .scrollContentBackground(.hidden)
            .background(palette.background.ignoresSafeArea())
            .navigationTitle(template == nil ? "New template" : "Edit template")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Save") {
                        let t = JournalTemplate(
                            id: template?.id ?? UUID().uuidString,
                            name: name.trimmingCharacters(in: .whitespaces),
                            title: title,
                            body: bodyText,
                            tags: TagNames.parse(tagsText),
                            sortOrder: template?.sortOrder ?? 0,
                            builtIn: false
                        )
                        onSave(t)
                    }
                    .fontWeight(.semibold)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

// MARK: - 5. Reminders

public struct RemindersSettingsView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.journalPalette) private var palette
    @Environment(\.scenePhase) private var scenePhase
    @State private var permission = ReminderManager.Permission.unknown

    private var time: Binding<Date> {
        Binding {
            Calendar.current.date(from: DateComponents(hour: appState.settings.reminderHour, minute: appState.settings.reminderMinute)) ?? Date()
        } set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            appState.updateSettings {
                $0.reminderHour = parts.hour ?? 20
                $0.reminderMinute = parts.minute ?? 0
            }
        }
    }

    private func setting(_ path: WritableKeyPath<AppSettings, Bool>) -> Binding<Bool> {
        Binding(get: { appState.settings[keyPath: path] }, set: { on in appState.updateSettings { $0[keyPath: path] = on } })
    }

    public var body: some View {
        let withReminders = appState.activeHabits.filter { $0.reminderTime != nil }
        List {
            if permission == .denied, appState.settings.reminderEnabled || !withReminders.isEmpty {
                Section {
                    Text("Notifications are switched off for Journal, so no reminder can appear.")
                        .foregroundStyle(palette.error)
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                }
                .listRowBackground(palette.surfaceContainer)
            }

            Section {
                Toggle("Daily writing reminder", isOn: setting(\.reminderEnabled))
                    .tint(palette.primary)

                if appState.settings.reminderEnabled {
                    DatePicker("Time", selection: time, displayedComponents: .hourAndMinute)

                    HStack(spacing: 0) {
                        ForEach(Weekday.week(from: appState.settings.effectiveWeekStartIso)) { weekday in
                            let bit = 1 << (weekday.iso - 1)
                            let on = (appState.settings.reminderDays & bit) != 0
                            Button {
                                appState.updateSettings { s in
                                    // The last day stays: no day at all is what the switch above is for.
                                    if !on { s.reminderDays |= bit } else if s.reminderDays.nonzeroBitCount > 1 { s.reminderDays &= ~bit }
                                }
                            } label: {
                                Text(weekday.letter)
                                    .font(.caption.weight(.bold))
                                    .frame(width: 34, height: 34)
                                    .background(on ? palette.primary : palette.surfaceContainerHigh)
                                    .foregroundStyle(on ? palette.onPrimary : palette.onSurface)
                                    .clipShape(Circle())
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(weekday.name)
                            .accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }

                    Toggle("Skip it if I've already written today", isOn: setting(\.reminderSkipIfWritten))
                        .tint(palette.primary)
                }
            } header: {
                Text("Writing reminder")
            } footer: {
                Text("Notifications never include any journal text.")
            }
            .listRowBackground(palette.surfaceContainer)

            Section("Habit reminders") {
                if withReminders.isEmpty {
                    Text("None yet. A habit gets its reminder when you edit it.")
                        .font(.caption)
                        .foregroundStyle(palette.onSurfaceVariant)
                } else {
                    ForEach(withReminders) { h in
                        HStack {
                            Text("\(h.icon) \(h.name)")
                                .foregroundStyle(palette.onSurface)
                            Spacer()
                            Text(JournalFmt.clock(h.reminderTime ?? ""))
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(palette.primary)
                        }
                    }
                }
            }
            .listRowBackground(palette.surfaceContainer)
        }
        .scrollContentBackground(.hidden)
        .background(palette.background.ignoresSafeArea())
        .navigationTitle("Reminders")
        .task(id: scenePhase) { permission = await ReminderManager.permission() }
        .task(id: appState.settings.reminderEnabled) {
            // The answer to the question iOS asks when the first reminder is switched on.
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            permission = await ReminderManager.permission()
        }
    }
}

// MARK: - 6. Security & App Lock

public struct SecuritySettingsView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var lockManager: AppLockManager
    @Environment(\.journalPalette) private var palette

    @State private var pinSheet: PinSheet.Kind? = nil
    @State private var problem: String? = nil

    public var body: some View {
        List {
            Section {
                ForEach(LockMode.allCases, id: \.self) { mode in
                    Button { choose(mode) } label: {
                        HStack {
                            Text(mode.label).foregroundStyle(palette.onSurface)
                            Spacer()
                            if appState.settings.lockMode == mode {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(palette.primary)
                                    .accessibilityHidden(true)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .accessibilityAddTraits(appState.settings.lockMode == mode ? .isSelected : [])
                }
                if let problem { Text(problem).font(.subheadline).foregroundStyle(palette.error) }
            } header: {
                Text("Lock mode")
            } footer: {
                if appState.settings.lockMode == .pin {
                    Text("A forgotten PIN can't be reset. The way back in is to install Journal again and to restore a backup.")
                }
            }
            .listRowBackground(palette.surfaceContainer)

            if appState.settings.lockMode == .pin {
                Section("Journal PIN") {
                    Button(lockManager.hasPin ? "Change PIN" : "Set PIN") {
                        pinSheet = PinSheet.Kind(needsCurrent: lockManager.hasPin, target: .pin)
                    }
                    if lockManager.canUseBiometrics {
                        Toggle("Also allow \(lockManager.biometricLabel)", isOn: Binding(
                            get: { appState.settings.lockBiometric },
                            set: { on in appState.updateSettings { $0.lockBiometric = on } }
                        ))
                        .tint(palette.primary)
                    }
                }
                .listRowBackground(palette.surfaceContainer)
            }

            if appState.settings.lockMode != .off {
                Section {
                    Picker("Lock after leaving", selection: Binding(
                        get: { appState.settings.lockTimeout },
                        set: { t in appState.updateSettings { $0.lockTimeout = t } }
                    )) {
                        ForEach(LockTimeout.allCases, id: \.self) { t in
                            Text(t.label).tag(t)
                        }
                    }
                }
                .listRowBackground(palette.surfaceContainer)
            }

            Section {
                Toggle("Hide content in app switcher", isOn: Binding(
                    get: { appState.settings.secureScreen },
                    set: { on in appState.updateSettings { $0.secureScreen = on } }
                ))
                .tint(palette.primary)
            } header: {
                Text("Privacy")
            } footer: {
                Text("Covers your journal as soon as you leave the app.")
            }
            .listRowBackground(palette.surfaceContainer)
        }
        .scrollContentBackground(.hidden)
        .background(palette.background.ignoresSafeArea())
        .navigationTitle("App lock")
        .sheet(item: $pinSheet) { kind in
            PinSheet(kind: kind)
                .environmentObject(appState)
                .environmentObject(lockManager)
                .journalTheme(appState.settings)
        }
    }

    /// Whoever holds the unlocked phone for a moment must not be able to take the lock off.
    private func choose(_ mode: LockMode) {
        guard mode != appState.settings.lockMode else { return }
        problem = nil
        if mode == .device, !AppLockManager.phoneHasLock {
            problem = "Your iPhone has no passcode yet. Set one in its Settings first."
            return
        }
        let way = lockManager.way
        if way == .pin || mode == .pin {
            // Coming from the lock of the phone, that one has to be opened before a PIN can take its place.
            Task {
                if way == .device, await !confirmWithDevice() { return }
                pinSheet = PinSheet.Kind(needsCurrent: way == .pin, target: mode)
            }
        } else {
            Task { if await confirmWithDevice() { appState.updateSettings { $0.lockMode = mode } } }
        }
    }

    private func confirmWithDevice() async -> Bool {
        if await lockManager.authenticate("Change the lock of your journal") { return true }
        problem = lockManager.message
        return false
    }
}

/// Asks for the PIN in use, for a new one, or for both.
private struct PinSheet: View {
    struct Kind: Identifiable {
        let id = UUID()
        let needsCurrent: Bool
        let target: LockMode
    }

    @EnvironmentObject var appState: AppState
    @EnvironmentObject var lockManager: AppLockManager
    @Environment(\.journalPalette) private var palette
    @Environment(\.dismiss) private var dismiss
    let kind: Kind

    @State private var current = ""
    @State private var new = ""
    @State private var again = ""
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    if kind.needsCurrent {
                        Section("Your PIN now") { field("Current PIN", $current) }
                    }
                    if kind.target == .pin {
                        Section("New PIN, 4 to 8 digits") {
                            field("New PIN", $new)
                            field("New PIN again", $again)
                        }
                    }
                    if lockManager.waitSeconds > 0 {
                        Text("Too many wrong tries. Go on in \(lockManager.waitSeconds) s.").foregroundStyle(palette.error)
                    } else if let problem {
                        Text(problem).foregroundStyle(palette.error)
                    }
                }
                .listRowBackground(palette.surfaceContainer)
            }
            .scrollContentBackground(.hidden)
            .background(palette.background.ignoresSafeArea())
            .navigationTitle(kind.target == .pin ? "Journal PIN" : "Change the lock")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(kind.target == .pin ? "Save" : "OK") { save() }
                        .fontWeight(.semibold)
                        .disabled(lockManager.isChecking || lockManager.waitSeconds > 0)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func field(_ label: String, _ text: Binding<String>) -> some View {
        SecureField(label, text: text)
            .accessibilityLabel(label)
            .keyboardType(.numberPad)
    }

    private func save() {
        problem = nil
        if kind.target == .pin {
            guard (4...8).contains(new.count), new.allSatisfy({ ("0"..."9").contains($0) }) else {
                problem = "The new PIN needs 4 to 8 digits."
                return
            }
            guard new == again else {
                problem = "The two new PINs are not the same."
                return
            }
        }
        Task {
            if kind.needsCurrent, await !lockManager.check(pin: current) {
                problem = lockManager.message
                current = ""
                return
            }
            if kind.target == .pin, await !lockManager.setPin(new) {
                problem = "The PIN could not be stored in the keychain."
                return
            }
            appState.updateSettings { $0.lockMode = kind.target }
            dismiss()
        }
    }
}

// MARK: - 7. Trash (30-Day Soft Delete, Restore, Delete Forever, Empty)

public struct TrashView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.journalPalette) private var palette
    @State private var question: Question? = nil

    public var body: some View {
        List {
            if appState.trashedEntries.isEmpty {
                EmptyStateView(icon: "trash", title: "Trash is empty", message: "Deleted entries stay here for 30 days before permanent removal.")
                    .listRowBackground(Color.clear)
            } else {
              Section {
                ForEach(appState.trashedEntries) { entry in
                    NavigationLink {
                        EntryDetailView(entryId: entry.id)
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(entry.title.isEmpty ? (entry.preview.isEmpty ? "Untitled" : entry.preview) : entry.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(palette.onSurface)
                                .lineLimit(1)
                            Text(JournalFmt.fullDate(epochDay: entry.dayEpoch))
                                .font(.caption)
                                .foregroundStyle(palette.onSurfaceVariant)
                        }
                    }
                    .swipeActions(edge: .leading) {
                        Button {
                            appState.restoreEntries(ids: [entry.id])
                        } label: {
                            Label("Restore", systemImage: "arrow.uturn.backward")
                        }
                        .tint(palette.primary)
                    }
                    .swipeActions(edge: .trailing) {
                        Button {
                            question = Question(
                                title: "Delete it for good?", message: "This entry, its photos and voice notes can't be brought back.", button: "Delete"
                            ) { appState.permanentlyDeleteEntries(ids: [entry.id]) }
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                        .tint(palette.error)
                    }
                }
                .listRowBackground(palette.surfaceContainer)
              } footer: {
                  Text("Swipe an entry to the right to restore it, to the left to delete it for good. After 30 days they go by themselves.")
              }
            }
        }
        .scrollContentBackground(.hidden)
        .background(palette.background.ignoresSafeArea())
        .navigationTitle("Trash")
        .toolbar {
            if !appState.trashedEntries.isEmpty {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Empty", role: .destructive) {
                        question = Question(
                            title: "Empty the trash?",
                            message: "\(JournalFmt.count(appState.trashedEntries.count, "entry")) with all photos and voice notes will be gone for good.",
                            button: "Empty trash"
                        ) { appState.emptyTrash() }
                    }
                    .foregroundStyle(palette.error)
                }
            }
        }
        .asks($question)
    }
}

// MARK: - 8. Appearance & Writing (with Live Preview!)

public struct AppearanceSettingsView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.journalPalette) private var palette
    @Environment(\.writingStyle) private var writing

    public var body: some View {
        List {
            Section("Theme") {
                Picker("Appearance", selection: Binding(
                    get: { appState.settings.theme },
                    set: { m in appState.updateSettings { $0.theme = m } }
                )) {
                    ForEach(ThemeMode.allCases, id: \.self) { m in
                        Text(m.label).tag(m)
                    }
                }
                .pickerStyle(.segmented)
            }
            .listRowBackground(palette.surfaceContainer)

            Section("Writing typography") {
                Toggle("Serif font for entries", isOn: Binding(
                    get: { appState.settings.serif },
                    set: { v in appState.updateSettings { $0.serif = v } }
                ))
                .tint(palette.primary)

                Picker("Text size", selection: Binding(
                    get: { appState.settings.textSize },
                    set: { sz in appState.updateSettings { $0.textSize = sz } }
                )) {
                    ForEach(TextSize.allCases, id: \.self) { sz in
                        Text(sz.label).tag(sz)
                    }
                }

                // Live editorial typography preview
                VStack(alignment: .leading, spacing: 6) {
                    Text("A quiet morning walk")
                        .font(writing.font(size: 20, weight: .bold))
                        .foregroundStyle(palette.onSurface)
                    Text("The pines smelled sharp after the rain, and the trail was completely still. Writing a few lines before coffee keeps the whole day grounded.")
                        .font(writing.font(size: 16))
                        .foregroundStyle(palette.onSurfaceVariant)
                        .lineSpacing(4 * writing.scale)
                }
                .padding(.vertical, 6)
            }
            .listRowBackground(palette.surfaceContainer)

            Section("Journaling defaults") {
                if appState.notebooks.count > 1 {
                    Picker("Default journal", selection: Binding(
                        get: { appState.defaultJournalId },
                        set: { id in appState.updateSettings { $0.defaultJournalId = id } }
                    )) {
                        ForEach(appState.notebooks) { nb in
                            Text(nb.name).tag(nb.id)
                        }
                    }
                }

                Picker("Week starts on", selection: Binding(
                    get: { appState.settings.weekStart },
                    set: { w in appState.updateSettings { $0.weekStart = w } }
                )) {
                    Text("System default").tag(0)
                    Text("Monday").tag(1)
                    Text("Sunday").tag(7)
                    Text("Saturday").tag(6)
                }

                Toggle("Show daily writing prompts", isOn: Binding(
                    get: { appState.settings.showPrompts },
                    set: { v in appState.updateSettings { $0.showPrompts = v } }
                ))
                .tint(palette.primary)
            }
            .listRowBackground(palette.surfaceContainer)

            Section {
                Toggle("Add the weather with a location", isOn: Binding(
                    get: { appState.settings.weatherLookup },
                    set: { v in appState.updateSettings { $0.weatherLookup = v } }
                ))
                .tint(palette.primary)
            } footer: {
                Text("Asks open-meteo.com about the place, without anything from your journal.")
            }
            .listRowBackground(palette.surfaceContainer)
        }
        .scrollContentBackground(.hidden)
        .background(palette.background.ignoresSafeArea())
        .navigationTitle("Appearance & writing")
    }
}

// MARK: - 9. About

public struct AboutSettingsView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.journalPalette) private var palette

    public var body: some View {
        let ver = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"

        ScrollView {
            VStack(spacing: 16) {
                Image(systemName: "book.closed.fill")
                    .font(.system(size: 56))
                    .foregroundStyle(palette.primary)
                    .padding(.top, 24)
                Text(verbatim: "Journal")
                    .font(.system(size: 28, weight: .bold, design: .serif))
                    .foregroundStyle(palette.onSurface)
                Text("Version \(ver)")
                    .font(.subheadline)
                    .foregroundStyle(palette.onSurfaceVariant)

                AppCard {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Private & Offline-First")
                            .font(.headline)
                            .foregroundStyle(palette.primary)
                        Text("Your entries, habits, photos, and voice notes stay on your device. Optional encrypted backups (AES-256-GCM) can sync to your own NAS over WebDAV or any folder you choose.")
                            .font(.subheadline)
                            .foregroundStyle(palette.onSurfaceVariant)
                        Divider().overlay(palette.outlineVariant)
                        HStack {
                            Text("Entries").foregroundStyle(palette.onSurfaceVariant)
                            Spacer()
                            Text("\(appState.activeEntries.count)").fontWeight(.semibold)
                        }
                        HStack {
                            Text("Habits").foregroundStyle(palette.onSurfaceVariant)
                            Spacer()
                            Text("\(appState.activeHabits.count)").fontWeight(.semibold)
                        }
                    }
                    .padding(16)
                }
            }
            .padding(20)
        }
        .background(palette.background.ignoresSafeArea())
        .navigationTitle("About")
    }
}
