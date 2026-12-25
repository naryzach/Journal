import SwiftUI
#if canImport(JournalKit)
import JournalKit
#endif

// MARK: - 1. Journals CRUD

public struct JournalsSettingsView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.journalPalette) private var palette

    @State private var editingNotebook: JournalNotebook? = nil
    @State private var showingNew = false

    public var body: some View {
        List {
            ForEach(appState.notebooks) { nb in
                let count = appState.activeEntries.filter { $0.journalId == nb.id }.count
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
                        .font(.caption.weight(.semibold))
                }
                .swipeActions {
                    if appState.notebooks.count > 1 {
                        Button(role: .destructive) {
                            appState.deleteNotebook(id: nb.id)
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
            }
            .listRowBackground(palette.surfaceContainer)
        }
        .scrollContentBackground(.hidden)
        .background(palette.background.ignoresSafeArea())
        .navigationTitle("Journals")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button { showingNew = true } label: { Image(systemName: "plus") }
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
                Section("Name") {
                    TextField("Journal name", text: $name)
                }
                Section("Color") {
                    HStack(spacing: 12) {
                        ForEach(JournalPalettes.journalColors, id: \.self) { c in
                            let sel = color == c
                            Button { color = c } label: {
                                ZStack {
                                    Circle().fill(Color(argb: c)).frame(width: 30, height: 30)
                                    if sel {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 12, weight: .bold))
                                            .foregroundStyle(.white)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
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
        .presentationDetents([.medium])
    }
}

// MARK: - 2. People CRUD (Rename / Merge / Remove + Filtered View)

public struct PeopleSettingsView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.journalPalette) private var palette
    @State private var renamingPerson: String? = nil
    @State private var renameText: String = ""
    @State private var filteredTarget: FilteredListTarget? = nil

    public var body: some View {
        List {
            if appState.peopleCounts.isEmpty {
                EmptyStateView(icon: "person.2", title: "No people yet", message: "Tag people you spent time with in the editor.")
                    .listRowBackground(Color.clear)
            } else {
                ForEach(appState.peopleCounts, id: \.person) { item in
                    HStack {
                        Button {
                            filteredTarget = .person(item.person)
                        } label: {
                            HStack {
                                PersonChip(person: item.person)
                                Spacer()
                                Text(JournalFmt.count(item.count, "entry"))
                                    .font(.caption)
                                    .foregroundStyle(palette.onSurfaceVariant)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    .swipeActions {
                        Button(role: .destructive) {
                            appState.deletePerson(item.person)
                        } label: {
                            Label("Remove", systemImage: "trash")
                        }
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
            }
        }
        .scrollContentBackground(.hidden)
        .background(palette.background.ignoresSafeArea())
        .navigationTitle("People")
        .alert("Rename or merge person", isPresented: Binding(get: { renamingPerson != nil }, set: { if !$0 { renamingPerson = nil } })) {
            TextField("Name", text: $renameText)
            Button("Save") {
                if let old = renamingPerson { appState.renamePerson(from: old, to: renameText) }
                renamingPerson = nil
            }
            Button("Cancel", role: .cancel) { renamingPerson = nil }
        } message: {
            Text("Using an existing name merges both together.")
        }
        .sheet(item: $filteredTarget) { target in
            NavigationStack {
                FilteredEntriesListView(target: target)
                    .environmentObject(appState)
                    .journalTheme(appState.settings)
            }
        }
    }
}

// MARK: - 3. Tags CRUD (Rename / Merge / Remove + Filtered View)

public struct TagsSettingsView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.journalPalette) private var palette
    @State private var renamingTag: String? = nil
    @State private var renameText: String = ""
    @State private var filteredTarget: FilteredListTarget? = nil

    public var body: some View {
        List {
            if appState.tagCounts.isEmpty {
                EmptyStateView(icon: "tag", title: "No tags yet", message: "Add #tags in the editor to group entries by topic.")
                    .listRowBackground(Color.clear)
            } else {
                ForEach(appState.tagCounts, id: \.tag) { item in
                    Button {
                        filteredTarget = .tag(item.tag)
                    } label: {
                        HStack {
                            TagChip(tag: item.tag)
                            Spacer()
                            Text(JournalFmt.count(item.count, "entry"))
                                .font(.caption)
                                .foregroundStyle(palette.onSurfaceVariant)
                        }
                    }
                    .buttonStyle(.plain)
                    .swipeActions {
                        Button(role: .destructive) {
                            appState.deleteTag(item.tag)
                        } label: {
                            Label("Remove", systemImage: "trash")
                        }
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
            }
        }
        .scrollContentBackground(.hidden)
        .background(palette.background.ignoresSafeArea())
        .navigationTitle("Tags")
        .alert("Rename or merge tag", isPresented: Binding(get: { renamingTag != nil }, set: { if !$0 { renamingTag = nil } })) {
            TextField("Tag name", text: $renameText)
            Button("Save") {
                if let old = renamingTag { appState.renameTag(from: old, to: renameText) }
                renamingTag = nil
            }
            Button("Cancel", role: .cancel) { renamingTag = nil }
        } message: {
            Text("Using an existing tag merges both together.")
        }
        .sheet(item: $filteredTarget) { target in
            NavigationStack {
                FilteredEntriesListView(target: target)
                    .environmentObject(appState)
                    .journalTheme(appState.settings)
            }
        }
    }
}

// MARK: - 4. Editable Templates

public struct TemplatesSettingsView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.journalPalette) private var palette

    @State private var showingNew = false
    @State private var editingTemplate: JournalTemplate? = nil

    public var body: some View {
        List {
            if !appState.customTemplates.isEmpty {
                Section("Your templates") {
                    ForEach(appState.customTemplates) { t in
                        Button {
                            editingTemplate = t
                        } label: {
                            templateRow(t)
                        }
                        .buttonStyle(.plain)
                        .swipeActions {
                            Button(role: .destructive) {
                                appState.deleteTemplate(id: t.id)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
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
                Text("Templates support {date}, {weekday}, {time}, and {year}.")
            }
            .listRowBackground(palette.surfaceContainer)
        }
        .scrollContentBackground(.hidden)
        .background(palette.background.ignoresSafeArea())
        .navigationTitle("Templates")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button { showingNew = true } label: { Image(systemName: "plus") }
            }
        }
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
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(palette.onSurface)
            Text(Md.preview(t.body, max: 90))
                .font(.caption)
                .foregroundStyle(palette.onSurfaceVariant)
                .lineLimit(1)
        }
        .padding(.vertical, 2)
    }
}

private struct TemplateEditorSheet: View {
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
                Section("Template") {
                    TextField("Template name", text: $name)
                    TextField("Default title (supports {date}, {weekday})", text: $title)
                    TextField("Tags (comma separated)", text: $tagsText)
                        .textInputAutocapitalization(.never)
                }
                Section("Body (Markdown)") {
                    TextEditor(text: $bodyText)
                        .frame(minHeight: 160)
                }
            }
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
    @State private var reminderDate = Date()

    private let dayLetters = ["M", "T", "W", "T", "F", "S", "S"]

    public var body: some View {
        List {
            Section {
                Toggle("Daily writing reminder", isOn: Binding(
                    get: { appState.settings.reminderEnabled },
                    set: { on in appState.updateSettings { $0.reminderEnabled = on } }
                ))
                .tint(palette.primary)

                if appState.settings.reminderEnabled {
                    DatePicker("Time", selection: $reminderDate, displayedComponents: .hourAndMinute)
                        .onChange(of: reminderDate) { d in
                            let comps = Calendar.current.dateComponents([.hour, .minute], from: d)
                            appState.updateSettings {
                                $0.reminderHour = comps.hour ?? 20
                                $0.reminderMinute = comps.minute ?? 0
                            }
                        }

                    HStack {
                        ForEach(0..<7, id: \.self) { idx in
                            let bit = 1 << idx
                            let on = (appState.settings.reminderDays & bit) != 0
                            Button {
                                appState.updateSettings { s in
                                    if on && s.reminderDays.nonzeroBitCount > 1 { s.reminderDays &= ~bit }
                                    else { s.reminderDays |= bit }
                                }
                            } label: {
                                Text(dayLetters[idx])
                                    .font(.caption.weight(.bold))
                                    .frame(width: 34, height: 34)
                                    .background(on ? palette.primary : palette.surfaceContainerHigh)
                                    .foregroundStyle(on ? palette.onPrimary : palette.onSurface)
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)
                            if idx < 6 { Spacer() }
                        }
                    }
                }
            } header: {
                Text("Writing reminder")
            } footer: {
                Text("Notifications never include any journal text.")
            }
            .listRowBackground(palette.surfaceContainer)

            Section("Habit reminders") {
                let withReminders = appState.activeHabits.filter { $0.reminderTime != nil }
                if withReminders.isEmpty {
                    Text("No habit reminders set. Edit a habit to add a daily reminder time.")
                        .font(.caption)
                        .foregroundStyle(palette.onSurfaceVariant)
                } else {
                    ForEach(withReminders) { h in
                        HStack {
                            Text("\(h.icon) \(h.name)")
                                .foregroundStyle(palette.onSurface)
                            Spacer()
                            Text(h.reminderTime ?? "")
                                .font(.caption.monospacedDigit())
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
        .onAppear {
            var comps = DateComponents()
            comps.hour = appState.settings.reminderHour
            comps.minute = appState.settings.reminderMinute
            reminderDate = Calendar.current.date(from: comps) ?? Date()
        }
    }
}

// MARK: - 6. Security & App Lock

public struct SecuritySettingsView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var lockManager: AppLockManager
    @Environment(\.journalPalette) private var palette

    @State private var showingPinSetup = false
    @State private var newPin = ""
    @State private var confirmPin = ""
    @State private var pinSetupError: String? = nil

    public var body: some View {
        List {
            Section("Lock mode") {
                ForEach(LockMode.allCases, id: \.self) { mode in
                    Button {
                        if mode == .pin && !lockManager.hasPinConfigured {
                            showingPinSetup = true
                        } else {
                            appState.updateSettings { $0.lockMode = mode }
                        }
                    } label: {
                        HStack {
                            Text(mode.label).foregroundStyle(palette.onSurface)
                            Spacer()
                            if appState.settings.lockMode == mode {
                                Image(systemName: "checkmark").foregroundStyle(palette.primary)
                            }
                        }
                    }
                }
            }
            .listRowBackground(palette.surfaceContainer)

            if appState.settings.lockMode == .pin {
                Section("Journal PIN") {
                    Button(lockManager.hasPinConfigured ? "Change PIN" : "Set PIN") {
                        showingPinSetup = true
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
                Section("Auto-lock timeout") {
                    Picker("Lock after leaving app", selection: Binding(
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
                Text("Covers your journal with a privacy screen whenever the app moves to the background.")
            }
            .listRowBackground(palette.surfaceContainer)
        }
        .scrollContentBackground(.hidden)
        .background(palette.background.ignoresSafeArea())
        .navigationTitle("App lock")
        .sheet(isPresented: $showingPinSetup) {
            NavigationStack {
                Form {
                    Section("Choose a 4–8 digit PIN") {
                        SecureField("New PIN", text: $newPin)
                            .keyboardType(.numberPad)
                        SecureField("Confirm PIN", text: $confirmPin)
                            .keyboardType(.numberPad)
                        if let err = pinSetupError {
                            Text(err).font(.caption).foregroundStyle(palette.error)
                        }
                    }
                }
                .navigationTitle("Set Journal PIN")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button("Cancel") {
                            newPin = ""; confirmPin = ""; pinSetupError = nil; showingPinSetup = false
                        }
                    }
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("Save") {
                            guard newPin.count >= 4 && newPin.count <= 8 && newPin.allSatisfy(\.isNumber) else {
                                pinSetupError = "Enter 4 to 8 digits."
                                return
                            }
                            guard newPin == confirmPin else {
                                pinSetupError = "PINs do not match."
                                return
                            }
                            lockManager.setPin(newPin)
                            appState.updateSettings { $0.lockMode = .pin }
                            newPin = ""; confirmPin = ""; pinSetupError = nil
                            showingPinSetup = false
                        }
                        .fontWeight(.semibold)
                    }
                }
            }
            .presentationDetents([.medium])
        }
    }
}

// MARK: - 7. Trash (30-Day Soft Delete, Restore, Delete Forever, Empty)

public struct TrashView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.journalPalette) private var palette
    @State private var confirmingEmpty = false

    public var body: some View {
        List {
            if appState.trashedEntries.isEmpty {
                EmptyStateView(icon: "trash", title: "Trash is empty", message: "Deleted entries stay here for 30 days before permanent removal.")
                    .listRowBackground(Color.clear)
            } else {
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
                        Button(role: .destructive) {
                            appState.permanentlyDeleteEntries(ids: [entry.id])
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
                .listRowBackground(palette.surfaceContainer)
            }
        }
        .scrollContentBackground(.hidden)
        .background(palette.background.ignoresSafeArea())
        .navigationTitle("Trash")
        .toolbar {
            if !appState.trashedEntries.isEmpty {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Empty", role: .destructive) {
                        confirmingEmpty = true
                    }
                    .foregroundStyle(palette.error)
                }
            }
        }
        .alert("Empty trash?", isPresented: $confirmingEmpty) {
            Button("Empty trash", role: .destructive) { appState.emptyTrash() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("All trashed entries and their attachments will be deleted forever.")
        }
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

                Toggle("Fetch weather when adding location", isOn: Binding(
                    get: { appState.settings.weatherLookup },
                    set: { v in appState.updateSettings { $0.weatherLookup = v } }
                ))
                .tint(palette.primary)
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
        let ver = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.1.4"
        let bundle = Bundle.main.bundleIdentifier ?? "com.ryangustafson.Journal"

        ScrollView {
            VStack(spacing: 16) {
                Image(systemName: "book.closed.fill")
                    .font(.system(size: 56))
                    .foregroundStyle(palette.primary)
                    .padding(.top, 24)
                Text("Journal")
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
                        HStack {
                            Text("Bundle ID").foregroundStyle(palette.onSurfaceVariant)
                            Spacer()
                            Text(bundle).font(.caption).foregroundStyle(palette.onSurfaceVariant)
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
