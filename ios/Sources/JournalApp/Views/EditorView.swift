import SwiftUI
import AVFoundation
import UIKit
import PhotosUI
#if canImport(JournalKit)
import JournalKit
#endif

/// Full-featured Markdown Editor matching Android `EditorScreen.kt`:
/// - Two-row sticky bottom toolbar above keyboard (commit 7fbcc47):
///   Row 1: Pick photo, Take photo, Voice note, Mood, People, Tags, Location/Weather, Template, Prompt
///   Row 2: Selection/cursor-aware Bold, Italic, Cycle Heading, Bulleted list, Numbered list, Checklist, Quote, Link
/// - Keeps cursor in view while typing above keyboard & toolbar (commit 9f73756)
/// - Smart list continuation on Enter
/// - Undo / Redo stack
/// - Tappable Journal / Date / Time chips (back-dating!)
/// - Removable PersonChip & TagChip + "+ person" / "+ tag" pills
/// - Autosave ("Saving…" / "Saved" / quiet habit-completion banner "✓ <Habit> is done for today")
public struct EditorView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.journalPalette) private var palette
    @Environment(\.writingStyle) private var writing
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    let request: EditorLaunchRequest

    @State private var entryId: String
    @State private var journalId: String
    @State private var title: String
    @State private var bodyText: String
    @State private var selectionRange: NSRange
    @State private var createdAt: Int64
    @State private var zoneId: String
    @State private var mood: Mood
    @State private var starred: Bool
    @State private var placeName: String
    @State private var latitude: Double?
    @State private var longitude: Double?
    @State private var weather: String
    @State private var tags: [String]
    @State private var people: [String]
    @State private var attachments: [JournalAttachment]

    @State private var isExisting: Bool
    @State private var persisted: Bool
    @State private var userChanged: Bool = false
    @State private var saveStatus: SaveStatus = .idle
    @State private var autosaveTask: Task<Void, Never>? = nil

    @State private var undoStack = UndoStack()
    @State private var canUndo = false
    @State private var canRedo = false

    // Dialogs & pickers
    @State private var showingDatePicker = false
    @State private var showingTimePicker = false
    @State private var showingMoodPicker = false
    @State private var showingPeopleDialog = false
    @State private var showingTagsDialog = false
    @State private var showingTemplateSheet = false
    @State private var showingPromptDialog = false
    @State private var showingCamera = false
    @State private var showingRecordDialog = false
    @State private var confirmingDelete = false
    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    @State private var showingPhotoPicker = false
    @State private var locating = false
    @State private var transientAlert: String? = nil
    /// Photos that are still being read. The editor waits for them before it closes.
    @State private var importTask: Task<Void, Never>? = nil
    @State private var isAddingPhotos = false
    @State private var isClosing = false
    @State private var hasAppeared = false

    @StateObject private var voiceRecorder = VoiceRecorderController()
    @State private var locationFetcher = LocationWeatherFetcher()

    private enum SaveStatus { case idle, dirty, saved }

    public init(request: EditorLaunchRequest) {
        self.request = request
        if let existing = request.entry {
            _entryId = State(initialValue: existing.id)
            _journalId = State(initialValue: existing.journalId)
            _title = State(initialValue: existing.title)
            _bodyText = State(initialValue: existing.body)
            let len = (existing.body as NSString).length
            _selectionRange = State(initialValue: NSRange(location: len, length: 0))
            _createdAt = State(initialValue: existing.createdAt)
            _zoneId = State(initialValue: existing.zoneId)
            _mood = State(initialValue: existing.mood)
            _starred = State(initialValue: existing.starred)
            _placeName = State(initialValue: existing.placeName)
            _latitude = State(initialValue: existing.latitude)
            _longitude = State(initialValue: existing.longitude)
            _weather = State(initialValue: existing.weather)
            _tags = State(initialValue: existing.tags)
            _people = State(initialValue: existing.people)
            _attachments = State(initialValue: existing.attachments)
            _isExisting = State(initialValue: true)
            _persisted = State(initialValue: true)
        } else {
            let now = Date()
            let zone = TimeZone.current.identifier
            var initialMillis = Int64(now.timeIntervalSince1970 * 1000)
            if let dayEpoch = request.dayEpoch {
                initialMillis = EpochDay.withDay(existingMillis: initialMillis, newDayEpoch: dayEpoch, zoneId: zone)
            }
            let targetDate = Date(timeIntervalSince1970: Double(initialMillis) / 1000.0)
            var initialTitle = ""
            var initialBody = ""
            var initialTags: [String] = []

            if let tmpl = request.template {
                initialTitle = Templates.fill(tmpl.title, at: targetDate)
                initialBody = Templates.fill(tmpl.body, at: targetDate)
                initialTags = tmpl.tags
            } else if let prompt = request.prompt, !prompt.isEmpty {
                initialBody = "> \(prompt)\n\n"
            }

            _entryId = State(initialValue: UUID().uuidString)
            _journalId = State(initialValue: request.journalId ?? "personal")
            _title = State(initialValue: initialTitle)
            _bodyText = State(initialValue: initialBody)
            let len = (initialBody as NSString).length
            _selectionRange = State(initialValue: NSRange(location: len, length: 0))
            _createdAt = State(initialValue: initialMillis)
            _zoneId = State(initialValue: zone)
            _mood = State(initialValue: .none)
            _starred = State(initialValue: false)
            _placeName = State(initialValue: "")
            _latitude = State(initialValue: nil)
            _longitude = State(initialValue: nil)
            _weather = State(initialValue: "")
            _tags = State(initialValue: initialTags)
            _people = State(initialValue: [])
            _attachments = State(initialValue: [])
            _isExisting = State(initialValue: false)
            _persisted = State(initialValue: false)
        }
    }

    private var currentWordCount: Int {
        Md.wordCount(title + "\n" + bodyText)
    }

    private var statusText: String {
        if let habitMsg = appState.habitBannerMessage {
            return habitMsg
        }
        switch saveStatus {
        case .saved: return "Saved"
        case .dirty: return "Saving…"
        case .idle: return isExisting ? "" : "New entry"
        }
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Group {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            // Journal, Date, Time chips (back-dating!)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    journalPickerChip
                                    dateChip
                                    timeChip
                                }
                            }

                            // Title field
                            TextField("Title", text: $title, axis: .vertical)
                                .accessibilityLabel("Title")
                                .font(writing.font(size: 26, weight: .bold))
                                .foregroundStyle(palette.onSurface)
                                .onChange(of: title) { typed in
                                    // The title is one paragraph.
                                    if typed.contains("\n") { title = typed.replacingOccurrences(of: "\n", with: "") }
                                    markDirty()
                                }

                            // Cursor-aware Markdown Body Editor
                            CursorAwareTextView(
                                text: $bodyText,
                                selection: $selectionRange,
                                font: writing.uiFont(size: 17),
                                textColor: UIColor(palette.onSurface),
                                tintColor: UIColor(palette.primary),
                                placeholder: "Write something…",
                                placeholderColor: UIColor(palette.outline.opacity(0.7)),
                                onTextEdited: { oldText, newText, newSelection in
                                    handleBodyEdited(oldText: oldText, newText: newText, newSelection: newSelection)
                                }
                            )

                            // Photos preview strip
                            let photos = attachments.filter { $0.kind == .photo }
                            if !photos.isEmpty {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 8) {
                                        ForEach(photos) { p in
                                            ZStack(alignment: .topTrailing) {
                                                PhotoThumbnailView(url: appState.mediaURL(for: p.fileName), size: CGSize(width: 104, height: 104), cornerRadius: 12)
                                                Button {
                                                    removeAttachment(p)
                                                } label: {
                                                    Image(systemName: "xmark")
                                                        .font(.system(size: 10, weight: .bold))
                                                        .foregroundStyle(.white)
                                                        .frame(width: 24, height: 24)
                                                        .background(Color.black.opacity(0.6))
                                                        .clipShape(Circle())
                                                        .frame(width: 44, height: 44, alignment: .topTrailing)
                                                        .contentShape(Rectangle())
                                                }
                                                .padding(4)
                                                .accessibilityLabel("Remove the photo")
                                            }
                                        }
                                    }
                                }
                            }

                            if isAddingPhotos {
                                HStack(spacing: 8) {
                                    ProgressView()
                                    Text("Adding photos…")
                                        .font(.subheadline)
                                        .foregroundStyle(palette.onSurfaceVariant)
                                }
                            }

                            // Audio notes list
                            let audio = attachments.filter { $0.kind == .audio }
                            ForEach(audio) { a in
                                AudioRowView(url: appState.mediaURL(for: a.fileName), durationMs: a.durationMs) {
                                    removeAttachment(a)
                                }
                            }

                            // Metadata pills (Mood, Place, Weather, People, Tags + add pills)
                            FlowLayout(horizontalSpacing: 8, verticalSpacing: 8) {
                                if mood != .none {
                                    Button { showingMoodPicker = true } label: {
                                        HStack(spacing: 5) {
                                            VectorMoodIcon(mood: mood, size: 16)
                                            Text(mood.label)
                                                .font(.caption.weight(.medium))
                                                .foregroundStyle(palette.onSurface)
                                        }
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(palette.surfaceContainerHigh)
                                        .clipShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                                if !placeName.isEmpty {
                                    Button {
                                        placeName = ""; latitude = nil; longitude = nil; weather = ""; markDirty()
                                    } label: {
                                        HStack(spacing: 4) {
                                            Image(systemName: "mappin").font(.caption2)
                                            Text(placeName).font(.caption.weight(.medium))
                                            Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                                        }
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(palette.surfaceContainerHigh)
                                        .foregroundStyle(palette.onSurfaceVariant)
                                        .clipShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Remove the place, \(placeName)")
                                }
                                if !weather.isEmpty {
                                    Button {
                                        weather = ""; markDirty()
                                    } label: {
                                        HStack(spacing: 4) {
                                            Image(systemName: "sun.max").font(.caption2)
                                            Text(weather).font(.caption.weight(.medium))
                                            Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
                                        }
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(palette.surfaceContainerHigh)
                                        .foregroundStyle(palette.onSurfaceVariant)
                                        .clipShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Remove the weather, \(weather)")
                                }

                                ForEach(people, id: \.self) { p in
                                    PersonChip(person: p, showRemove: true) {
                                        people.removeAll { $0 == p }
                                        markDirty()
                                    }
                                }
                                PersonChip(person: "+ person") {
                                    showingPeopleDialog = true
                                }

                                ForEach(tags, id: \.self) { t in
                                    TagChip(tag: t, showRemove: true) {
                                        tags.removeAll { $0 == t }
                                        markDirty()
                                    }
                                }
                                TagChip(tag: "+ tag") {
                                    showingTagsDialog = true
                                }
                            }
                            .padding(.top, 4)

                            Text(JournalFmt.count(currentWordCount, "word"))
                                .font(.caption)
                                .foregroundStyle(palette.outline)
                                .padding(.top, 6)

                            Color.clear.frame(height: 40)
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, 8)
                    }
                    .scrollDismissesKeyboard(.interactively)
                }

                // Two-Row Sticky Bottom Toolbar above keyboard (commit 7fbcc47)
                twoRowToolbar
            }
            .background(palette.background.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        saveAndClose()
                    } label: {
                        Image(systemName: "chevron.left")
                    }
                    .accessibilityLabel("Back")
                    .disabled(isClosing)
                }
                ToolbarItem(placement: .principal) {
                    Text(statusText)
                        .font(.caption.weight(appState.habitBannerMessage != nil ? .semibold : .medium))
                        .foregroundStyle(appState.habitBannerMessage != nil ? palette.primary : palette.onSurfaceVariant)
                        .lineLimit(1)
                        .animation(.easeInOut(duration: 0.2), value: appState.habitBannerMessage)
                }
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    if canUndo {
                        Button { performUndo() } label: { Image(systemName: "arrow.uturn.backward") }
                            .accessibilityLabel("Undo")
                    }
                    if canRedo {
                        Button { performRedo() } label: { Image(systemName: "arrow.uturn.forward") }
                            .accessibilityLabel("Redo")
                    }
                    Button {
                        starred.toggle()
                        markDirty()
                    } label: {
                        Image(systemName: starred ? "star.fill" : "star")
                            .foregroundStyle(starred ? palette.tertiary : palette.onSurfaceVariant)
                    }
                    .accessibilityLabel(starred ? "Remove from favorites" : "Add to favorites")
                    Button {
                        saveAndClose()
                    } label: {
                        Image(systemName: "checkmark")
                            .fontWeight(.semibold)
                            .foregroundStyle(palette.primary)
                    }
                    .accessibilityLabel("Done")
                    .disabled(isClosing)
                    Menu {
                        Button(role: .destructive) {
                            confirmingDelete = true
                        } label: {
                            Label("Delete entry", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .accessibilityLabel("More actions")
                    }
                }
            }
            .onAppear {
                // It also appears again when the photo picker closes.
                guard !hasAppeared else { return }
                hasAppeared = true
                undoStack.reset(bodyText)
                syncUndoFlags()
                if journalId.isEmpty || !appState.notebooks.contains(where: { $0.id == journalId }) {
                    journalId = appState.defaultJournalId
                }
            }
            .onChange(of: scenePhase) { phase in
                // iOS may end the app at any time once it is off the screen.
                if phase == .background { keepEverything() }
            }
            .photosPicker(isPresented: $showingPhotoPicker, selection: $selectedPhotoItems, maxSelectionCount: 10, matching: .images)
            .onChange(of: selectedPhotoItems) { items in
                guard !items.isEmpty else { return }
                selectedPhotoItems = []
                addPhotos(items.map { item in { try? await item.loadTransferable(type: Data.self) } })
            }
            .fullScreenCover(isPresented: $showingCamera) {
                CameraImagePicker { data in addPhotos([{ data }]) }
                    .ignoresSafeArea()
            }
            .sheet(isPresented: $showingDatePicker) {
                DatePickerSheetView(millis: $createdAt, zoneId: zoneId, mode: .date) { markDirty() }
                    .journalTheme(appState.settings)
            }
            .sheet(isPresented: $showingTimePicker) {
                DatePickerSheetView(millis: $createdAt, zoneId: zoneId, mode: .time) { markDirty() }
                    .journalTheme(appState.settings)
            }
            .sheet(isPresented: $showingMoodPicker) {
                MoodPickerSheetView(mood: $mood) {
                    markDirty()
                    showingMoodPicker = false
                }
                .journalTheme(appState.settings)
            }
            .sheet(isPresented: $showingPeopleDialog) {
                ChipInputSheetView(
                    title: "People",
                    placeholder: "Add a person",
                    suggestionsHeader: "People you've mentioned",
                    isTag: false,
                    selected: $people,
                    suggestions: appState.peopleCounts.map(\.person)
                ) { markDirty() }
                .journalTheme(appState.settings)
            }
            .sheet(isPresented: $showingTagsDialog) {
                ChipInputSheetView(
                    title: "Tags",
                    placeholder: "Add a tag",
                    suggestionsHeader: "Your other tags",
                    isTag: true,
                    selected: $tags,
                    suggestions: appState.tagCounts.map(\.tag)
                ) { markDirty() }
                .journalTheme(appState.settings)
            }
            .sheet(isPresented: $showingTemplateSheet) {
                TemplatePickerSheetView(templates: appState.allTemplates) { tmpl in
                    applyTemplate(tmpl)
                    showingTemplateSheet = false
                }
                .journalTheme(appState.settings)
            }
            .sheet(isPresented: $showingPromptDialog) {
                PromptPickerSheetView { prompt in
                    let prefix = bodyText.isEmpty ? "" : "\n\n"
                    bodyText += "\(prefix)> \(prompt)\n\n"
                    let len = (bodyText as NSString).length
                    selectionRange = NSRange(location: len, length: 0)
                    undoStack.push(bodyText)
                    syncUndoFlags()
                    markDirty()
                    showingPromptDialog = false
                }
                .journalTheme(appState.settings)
            }
            .sheet(isPresented: $showingRecordDialog) {
                VoiceRecordSheetView(recorder: voiceRecorder) {
                    keepVoiceNote()
                } onCancel: {
                    voiceRecorder.cancel()
                    showingRecordDialog = false
                }
                .journalTheme(appState.settings)
            }
            .alert("Delete this entry?", isPresented: $confirmingDelete) {
                Button("Delete", role: .destructive) {
                    autosaveTask?.cancel()
                    importTask?.cancel()
                    isClosing = true
                    if persisted {
                        appState.trashEntries(ids: [entryId])
                    } else {
                        for a in attachments { appState.repository.deleteMedia(fileName: a.fileName) }
                    }
                    dismiss()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("It moves to the trash, where it stays for 30 days.")
            }
            .alert("That didn't work", isPresented: Binding(get: { transientAlert != nil }, set: { if !$0 { transientAlert = nil } })) {
                Button("OK") { transientAlert = nil }
            } message: {
                Text(transientAlert ?? "")
            }
        }
    }

    // MARK: - Top Metadata Chips

    private var journalPickerChip: some View {
        let nb = appState.notebook(for: journalId) ?? appState.notebooks.first
        return Menu {
            ForEach(appState.notebooks) { item in
                Button {
                    journalId = item.id
                    markDirty()
                } label: {
                    Label(item.name, systemImage: item.id == journalId ? "checkmark" : "book")
                }
            }
        } label: {
            HStack(spacing: 6) {
                ColorDot(color: Color(argb: nb?.color ?? JournalPalettes.journalColors[0]), size: 9)
                Text(nb?.name ?? "Journal")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(palette.onSurface)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(palette.surfaceContainerHigh)
            .clipShape(Capsule())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Journal, \(nb?.name ?? "")")
        }
        .disabled(appState.notebooks.count <= 1)
    }

    private var dateChip: some View {
        Button { showingDatePicker = true } label: {
            Text(JournalFmt.date(createdAt, zoneId: zoneId))
                .accessibilityLabel("Date, \(JournalFmt.date(createdAt, zoneId: zoneId))")
                .font(.caption.weight(.medium))
                .foregroundStyle(palette.onSurface)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(palette.surfaceContainerHigh)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var timeChip: some View {
        Button { showingTimePicker = true } label: {
            Text(JournalFmt.time(createdAt, zoneId: zoneId))
                .accessibilityLabel("Time, \(JournalFmt.time(createdAt, zoneId: zoneId))")
                .font(.caption.weight(.medium))
                .foregroundStyle(palette.onSurface)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(palette.surfaceContainerHigh)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Two-Row Sticky Bottom Toolbar (commit 7fbcc47)

    private var twoRowToolbar: some View {
        VStack(spacing: 0) {
            Divider().overlay(palette.outlineVariant.opacity(0.5))
            // Row 1: Media & metadata tools
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    toolButton("photo.on.rectangle.angled", "Add photos") {
                        showingPhotoPicker = true
                    }
                    if CameraImagePicker.isAvailable {
                        toolButton("camera", "Take photo") { openCamera() }
                    }
                    toolButton("mic", "Voice note") {
                        showingRecordDialog = true
                        voiceRecorder.start()
                    }
                    toolButton("face.smiling", "Mood") { showingMoodPicker = true }
                    toolButton("person", "People") { showingPeopleDialog = true }
                    toolButton("tag", "Tags") { showingTagsDialog = true }
                    if locating {
                        ProgressView()
                            .frame(width: 44, height: 44)
                            .accessibilityLabel("Looking for your location")
                    } else {
                        toolButton("location", "Location") { fetchLocation() }
                    }
                    toolButton("doc.badge.plus", "Template") { showingTemplateSheet = true }
                    toolButton("lightbulb", "Prompt") { showingPromptDialog = true }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
            }

            Divider().overlay(palette.outlineVariant.opacity(0.35))

            // Row 2: Selection/cursor-aware Markdown formatting tools
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    toolButton("bold", "Bold") { applyMdEdit(MdEdit.wrap(text: bodyText, start: selectionRange.location, end: selectionRange.location + selectionRange.length, marker: "**")) }
                    toolButton("italic", "Italic") { applyMdEdit(MdEdit.wrap(text: bodyText, start: selectionRange.location, end: selectionRange.location + selectionRange.length, marker: "*")) }
                    toolButton("textformat.size", "Heading") { applyMdEdit(MdEdit.cycleHeading(text: bodyText, cursor: selectionRange.location)) }
                    toolButton("list.bullet", "Bulleted list") { applyMdEdit(MdEdit.prefixLines(text: bodyText, start: selectionRange.location, end: selectionRange.location + selectionRange.length, prefix: "- ")) }
                    toolButton("list.number", "Numbered list") { applyMdEdit(MdEdit.prefixLines(text: bodyText, start: selectionRange.location, end: selectionRange.location + selectionRange.length, prefix: "1. ")) }
                    toolButton("checklist", "Checklist") { applyMdEdit(MdEdit.prefixLines(text: bodyText, start: selectionRange.location, end: selectionRange.location + selectionRange.length, prefix: "- [ ] ")) }
                    toolButton("text.quote", "Quote") { applyMdEdit(MdEdit.prefixLines(text: bodyText, start: selectionRange.location, end: selectionRange.location + selectionRange.length, prefix: "> ")) }
                    toolButton("link", "Link") { applyMdEdit(MdEdit.link(text: bodyText, start: selectionRange.location, end: selectionRange.location + selectionRange.length)) }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
            }
        }
        .background(palette.surfaceContainer)
    }

    private func toolButton(_ icon: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 17))
                .foregroundStyle(palette.onSurfaceVariant)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    // MARK: - Editing, Smart List Continuation, Undo/Redo, Autosave

    private func handleBodyEdited(oldText: String, newText: String, newSelection: NSRange) {
        let oldNS = oldText as NSString
        let newNS = newText as NSString
        // Smart list continuation when user inserts a single newline
        if newNS.length == oldNS.length + 1 && newSelection.length == 0 && newSelection.location > 0 && newNS.character(at: newSelection.location - 1) == 10 {
            if let cont = MdEdit.continueList(text: newText, cursor: newSelection.location) {
                bodyText = cont.text
                selectionRange = cont.range
                undoStack.push(cont.text)
                syncUndoFlags()
                markDirty()
                return
            }
        }
        bodyText = newText
        selectionRange = newSelection
        if newText != oldText {
            undoStack.push(newText)
            syncUndoFlags()
            markDirty()
        }
    }

    private func applyMdEdit(_ edit: TextEdit) {
        bodyText = edit.text
        selectionRange = edit.range
        undoStack.push(edit.text)
        syncUndoFlags()
        markDirty()
    }

    private func performUndo() {
        guard let prev = undoStack.undo() else { return }
        bodyText = prev
        selectionRange = NSRange(location: (prev as NSString).length, length: 0)
        syncUndoFlags()
        markDirty()
    }

    private func performRedo() {
        guard let next = undoStack.redo() else { return }
        bodyText = next
        selectionRange = NSRange(location: (next as NSString).length, length: 0)
        syncUndoFlags()
        markDirty()
    }

    private func syncUndoFlags() {
        canUndo = undoStack.canUndo
        canRedo = undoStack.canRedo
    }

    private func buildEntry() -> JournalEntry {
        // Merge explicit tags with any inline #hashtags typed in body
        var mergedTags = tags
        for ht in Md.hashtags(bodyText) where !mergedTags.contains(ht) {
            mergedTags.append(ht)
        }
        return JournalEntry(
            id: entryId,
            journalId: journalId,
            title: title.replacingOccurrences(of: "\n", with: " "),
            body: bodyText,
            createdAt: createdAt,
            zoneId: zoneId,
            mood: mood,
            starred: starred,
            placeName: placeName,
            latitude: latitude,
            longitude: longitude,
            weather: weather,
            tags: mergedTags,
            people: people,
            attachments: attachments,
            deletedAt: nil
        )
    }

    private func markDirty() {
        userChanged = true
        saveStatus = .dirty
        autosaveTask?.cancel()
        autosaveTask = Task {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard !Task.isCancelled else { return }
            persistNow()
        }
    }

    private func persistNow() {
        guard saveStatus == .dirty, !isClosing else { return }
        let draft = buildEntry()
        // An entry that became empty is only thrown away when the editor closes: the user may be about to write it anew.
        if draft.isBlank {
            saveStatus = .idle
            return
        }
        appState.saveEntry(draft)
        persisted = true
        saveStatus = .saved
    }

    private func keepEverything() {
        if voiceRecorder.state != .idle { keepVoiceNote() }
        autosaveTask?.cancel()
        persistNow()
        appState.repository.flush()
    }

    private func saveAndClose() {
        guard !isClosing else { return }
        Task {
            // Photos that were just picked belong to the entry.
            await importTask?.value
            guard !isClosing else { return }
            isClosing = true
            autosaveTask?.cancel()
            if userChanged {
                let draft = buildEntry()
                if draft.isBlank {
                    if persisted {
                        if isExisting { appState.trashEntries(ids: [entryId]) }
                        else { appState.permanentlyDeleteEntries(ids: [entryId]) }
                    }
                } else {
                    appState.saveEntry(draft)
                    persisted = true
                }
            }
            dismiss()
        }
    }

    // MARK: - Attachments, Templates, Location

    private func openCamera() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .denied, .restricted: transientAlert = "Journal may not use the camera. You can change that in the Settings of your iPhone."
        default: showingCamera = true
        }
    }

    /// One after the other, so that they keep their order and only one is in memory.
    private func addPhotos(_ photos: [() async -> Data?]) {
        let before = importTask
        isAddingPhotos = true
        importTask = Task {
            await before?.value
            var failed = 0
            for photo in photos where !Task.isCancelled {
                guard let original = await photo(), let data = await PhotoLoader.compress(original), !Task.isCancelled,
                      let fileName = try? appState.repository.saveMedia(data: data, fileExtension: "jpg") else {
                    failed += 1
                    continue
                }
                attachments.append(JournalAttachment(
                    entryId: entryId, kind: .photo, fileName: fileName, mime: "image/jpeg",
                    sizeBytes: Int64(data.count), sortOrder: (attachments.map(\.sortOrder).max() ?? -1) + 1
                ))
                markDirty()
            }
            isAddingPhotos = false
            if failed > 0, !Task.isCancelled {
                transientAlert = failed == 1 ? "One photo could not be added." : "\(failed) photos could not be added."
            }
        }
    }

    private func keepVoiceNote() {
        showingRecordDialog = false
        guard let note = voiceRecorder.take() else { return }
        let size = ((try? FileManager.default.attributesOfItem(atPath: note.file.path))?[.size] as? NSNumber)?.int64Value ?? 0
        guard let fileName = try? appState.repository.saveMedia(movingFrom: note.file, fileExtension: "m4a") else {
            transientAlert = "The voice note could not be saved. Is there free space on your iPhone?"
            return
        }
        attachments.append(JournalAttachment(
            entryId: entryId, kind: .audio, fileName: fileName, mime: "audio/mp4", sizeBytes: size,
            durationMs: note.durationMs, sortOrder: (attachments.map(\.sortOrder).max() ?? -1) + 1
        ))
        markDirty()
    }

    private func removeAttachment(_ att: JournalAttachment) {
        attachments.removeAll { $0.id == att.id }
        appState.repository.deleteMedia(fileName: att.fileName)
        markDirty()
    }

    private func applyTemplate(_ tmpl: JournalTemplate) {
        let targetDate = Date(timeIntervalSince1970: Double(createdAt) / 1000.0)
        if title.trimmingCharacters(in: .whitespaces).isEmpty {
            title = Templates.fill(tmpl.title, at: targetDate)
        }
        let filledBody = Templates.fill(tmpl.body, at: targetDate)
        bodyText = bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? filledBody
            : bodyText + "\n\n" + filledBody
        for t in tmpl.tags where !tags.contains(t) {
            tags.append(t)
        }
        let len = (bodyText as NSString).length
        selectionRange = NSRange(location: len, length: 0)
        undoStack.push(bodyText)
        syncUndoFlags()
        markDirty()
    }

    private func fetchLocation() {
        guard !locating else { return }
        locating = true
        Task {
            defer { locating = false }
            do {
                let res = try await locationFetcher.fetch(includeWeather: appState.settings.weatherLookup)
                placeName = res.placeName
                latitude = res.latitude
                longitude = res.longitude
                if !res.weather.isEmpty { weather = res.weather }
                markDirty()
            } catch {
                transientAlert = error.localizedDescription
            }
        }
    }
}

// MARK: - Cursor-Aware UITextView Wrapper (Selection + Auto-Sizing + Keep Cursor Visible)

private struct CursorAwareTextView: UIViewRepresentable {
    @Binding var text: String
    @Binding var selection: NSRange
    let font: UIFont
    let textColor: UIColor
    let tintColor: UIColor
    let placeholder: String
    let placeholderColor: UIColor
    let onTextEdited: (String, String, NSRange) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextView {
        let tv = UITextView()
        tv.isScrollEnabled = false
        tv.backgroundColor = .clear
        tv.font = font
        tv.textColor = textColor
        tv.tintColor = tintColor
        tv.textContainerInset = UIEdgeInsets(top: 6, left: 0, bottom: 24, right: 0)
        tv.textContainer.lineFragmentPadding = 0
        tv.autocapitalizationType = .sentences
        tv.autocorrectionType = .yes
        tv.delegate = context.coordinator
        tv.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let ph = UILabel()
        ph.text = placeholder
        ph.font = font
        ph.textColor = placeholderColor
        ph.isAccessibilityElement = false
        ph.translatesAutoresizingMaskIntoConstraints = false
        tv.addSubview(ph)
        NSLayoutConstraint.activate([
            ph.topAnchor.constraint(equalTo: tv.topAnchor, constant: 6),
            ph.leadingAnchor.constraint(equalTo: tv.leadingAnchor),
        ])
        context.coordinator.placeholderLabel = ph
        tv.text = text
        ph.isHidden = !text.isEmpty
        tv.accessibilityLabel = "Text of the entry"
        context.coordinator.followKeyboard(tv)
        return tv
    }

    /// As high as the text: the page around it scrolls.
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width > 0, width.isFinite else { return nil }
        return CGSize(width: width, height: max(220, uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height))
    }

    func updateUIView(_ tv: UITextView, context: Context) {
        context.coordinator.parent = self
        tv.font = font
        tv.textColor = textColor
        tv.tintColor = tintColor
        context.coordinator.placeholderLabel?.font = font
        context.coordinator.placeholderLabel?.textColor = placeholderColor

        // A Japanese word that isn't finished yet, for example. Any change from here would break it off.
        guard tv.markedTextRange == nil else { return }
        if tv.text != text {
            context.coordinator.isProgrammaticUpdate = true
            tv.text = text
            context.coordinator.isProgrammaticUpdate = false
        }
        context.coordinator.lastText = text
        let clampedLoc = max(0, min(selection.location, (tv.text as NSString).length))
        let clampedLen = max(0, min(selection.length, (tv.text as NSString).length - clampedLoc))
        let targetRange = NSRange(location: clampedLoc, length: clampedLen)
        if tv.selectedRange != targetRange {
            context.coordinator.isProgrammaticUpdate = true
            tv.selectedRange = targetRange
            context.coordinator.isProgrammaticUpdate = false
            context.coordinator.showCaret(tv)
        }
        context.coordinator.placeholderLabel?.isHidden = !tv.text.isEmpty
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: CursorAwareTextView
        var placeholderLabel: UILabel?
        var isProgrammaticUpdate = false
        var lastText: String
        private var keyboard: NSObjectProtocol?

        init(_ parent: CursorAwareTextView) {
            self.parent = parent
            self.lastText = parent.text
        }

        func textViewDidChange(_ textView: UITextView) {
            placeholderLabel?.isHidden = !textView.text.isEmpty
            guard !isProgrammaticUpdate else { return }
            let old = lastText
            let current = textView.text ?? ""
            lastText = current
            let sel = textView.selectedRange
            parent.onTextEdited(old, current, sel)
            showCaret(textView)
        }

        func followKeyboard(_ textView: UITextView) {
            keyboard = NotificationCenter.default.addObserver(forName: UIResponder.keyboardDidShowNotification, object: nil, queue: .main) { [weak self, weak textView] _ in
                if let textView, textView.isFirstResponder { self?.showCaret(textView) }
            }
        }

        deinit { if let keyboard { NotificationCenter.default.removeObserver(keyboard) } }

        /// Scrolls the page around the text just so far that the line that is being written can be seen.
        func showCaret(_ textView: UITextView) {
            DispatchQueue.main.async { [weak textView] in
                guard let textView, textView.isFirstResponder, let end = textView.selectedTextRange?.end else { return }
                var parent = textView.superview
                while let view = parent, !(view is UIScrollView) { parent = view.superview }
                guard let page = parent as? UIScrollView else { return }
                page.layoutIfNeeded()
                let caret = textView.caretRect(for: end)
                guard caret.minY.isFinite, caret.maxY.isFinite else { return }
                page.scrollRectToVisible(textView.convert(caret, to: page).insetBy(dx: 0, dy: -20), animated: false)
            }
        }

        func textViewDidChangeSelection(_ textView: UITextView) {
            guard !isProgrammaticUpdate else { return }
            let sel = textView.selectedRange
            if parent.selection != sel {
                DispatchQueue.main.async {
                    self.parent.selection = sel
                }
            }
        }
    }
}

// MARK: - Editor Support Sheets

private struct DatePickerSheetView: View {
    enum Mode { case date, time }
    @Environment(\.journalPalette) private var palette
    @Environment(\.dismiss) private var dismiss
    @Binding var millis: Int64
    let zoneId: String
    let mode: Mode
    let onChanged: () -> Void
    @State private var picked: Date

    init(millis: Binding<Int64>, zoneId: String, mode: Mode, onChanged: @escaping () -> Void) {
        self._millis = millis
        self.zoneId = zoneId
        self.mode = mode
        self.onChanged = onChanged
        self._picked = State(initialValue: Date(timeIntervalSince1970: Double(millis.wrappedValue) / 1000.0))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                if mode == .date {
                    DatePicker("Date", selection: $picked, displayedComponents: .date)
                        .datePickerStyle(.graphical)
                        .padding()
                } else {
                    DatePicker("Time", selection: $picked, displayedComponents: .hourAndMinute)
                        .datePickerStyle(.wheel)
                        .labelsHidden()
                        .padding()
                        .frame(maxWidth: .infinity)
                }
            }
            // The entry keeps the time zone it was written in.
            .environment(\.timeZone, EpochDay.timeZone(for: zoneId))
            .background(palette.background.ignoresSafeArea())
            .navigationTitle(mode == .date ? "Entry date" : "Entry time")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") {
                        let tz = EpochDay.timeZone(for: zoneId)
                        if mode == .date {
                            let newDay = EpochDay.from(date: picked, timeZone: tz)
                            millis = EpochDay.withDay(existingMillis: millis, newDayEpoch: newDay, zoneId: zoneId)
                        } else {
                            let cal = EpochDay.calendar(for: zoneId)
                            let hm = cal.dateComponents([.hour, .minute], from: picked)
                            millis = EpochDay.withTime(existingMillis: millis, hour: hm.hour ?? 12, minute: hm.minute ?? 0, zoneId: zoneId)
                        }
                        onChanged()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents(mode == .date ? [.height(520), .large] : [.medium])
    }
}

private struct MoodPickerSheetView: View {
    @Environment(\.journalPalette) private var palette
    @Environment(\.dismiss) private var dismiss
    @Binding var mood: Mood
    let onDone: () -> Void

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                MoodPickerRow(selection: $mood) { picked in
                    if picked != .none { onDone() }
                }
                if mood != .none {
                    Text(mood.label)
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(palette.moodColor(mood))
                } else {
                    Text("Tap a mood (tap again to clear)")
                        .font(.subheadline)
                        .foregroundStyle(palette.onSurfaceVariant)
                }
                Spacer()
            }
            .padding(24)
            .frame(maxWidth: .infinity)
            .background(palette.background.ignoresSafeArea())
            .navigationTitle("How are you feeling?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { onDone() }
                }
            }
        }
        .presentationDetents([.height(230)])
    }
}

private struct ChipInputSheetView: View {
    @Environment(\.journalPalette) private var palette
    @Environment(\.dismiss) private var dismiss
    let title: String
    let placeholder: String
    let suggestionsHeader: String
    let isTag: Bool
    @Binding var selected: [String]
    let suggestions: [String]
    let onChanged: () -> Void

    @State private var input = ""

    private var filteredSuggestions: [String] {
        let q = input.trimmingCharacters(in: .whitespaces).lowercased().replacingOccurrences(of: "#", with: "")
        return suggestions.filter { s in
            !selected.contains(where: { $0.lowercased() == s.lowercased() }) &&
                (q.isEmpty || s.lowercased().contains(q))
        }.prefix(16).map { $0 }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        TextField(placeholder, text: $input)
                            .accessibilityLabel(placeholder)
                            .textInputAutocapitalization(isTag ? .never : .words)
                            .submitLabel(.done)
                            .onSubmit { addFromInput() }
                            .padding(10)
                            .background(palette.surfaceContainerHigh)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        Button("Add") { addFromInput() }
                            .disabled(input.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    Text("Separate several with commas")
                        .font(.caption)
                        .foregroundStyle(palette.onSurfaceVariant)

                    if !selected.isEmpty {
                        FlowLayout(horizontalSpacing: 8, verticalSpacing: 8) {
                            ForEach(selected, id: \.self) { item in
                                if isTag {
                                    TagChip(tag: item, selected: true, showRemove: true) {
                                        selected.removeAll { $0 == item }
                                        onChanged()
                                    }
                                } else {
                                    PersonChip(person: item, selected: true, showRemove: true) {
                                        selected.removeAll { $0 == item }
                                        onChanged()
                                    }
                                }
                            }
                        }
                    }

                    if !filteredSuggestions.isEmpty {
                        Text(suggestionsHeader)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(palette.onSurfaceVariant)
                            .padding(.top, 4)
                        FlowLayout(horizontalSpacing: 8, verticalSpacing: 8) {
                            ForEach(filteredSuggestions, id: \.self) { item in
                                if isTag {
                                    TagChip(tag: item) { addOne(item) }
                                } else {
                                    PersonChip(person: item) { addOne(item) }
                                }
                            }
                        }
                    }
                }
                .padding(20)
            }
            .background(palette.background.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") {
                        addFromInput()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func addFromInput() {
        let parsed = isTag ? TagNames.parse(input) : TagNames.parsePeople(input)
        for item in parsed { addOne(item) }
        input = ""
    }

    private func addOne(_ item: String) {
        guard !selected.contains(where: { $0.lowercased() == item.lowercased() }) else { return }
        selected.append(item)
        onChanged()
    }
}

private struct TemplatePickerSheetView: View {
    @Environment(\.journalPalette) private var palette
    @Environment(\.dismiss) private var dismiss
    let templates: [JournalTemplate]
    let onPick: (JournalTemplate) -> Void

    var body: some View {
        NavigationStack {
            List(templates) { t in
                Button {
                    onPick(t)
                } label: {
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
                .listRowBackground(palette.surfaceContainer)
            }
            .scrollContentBackground(.hidden)
            .background(palette.background.ignoresSafeArea())
            .navigationTitle("Start from a template")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

private struct PromptPickerSheetView: View {
    @Environment(\.journalPalette) private var palette
    @Environment(\.dismiss) private var dismiss
    @State private var prompt = Prompts.random()
    let onUse: (String) -> Void

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                // Long questions and large letters can be scrolled, and are never cut off.
                ScrollView {
                    Text(prompt)
                        .font(.system(size: 19, design: .serif))
                        .foregroundStyle(palette.onSurface)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 16)
                }

                HStack(spacing: 12) {
                    Button("Another") {
                        prompt = Prompts.random(not: prompt)
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(palette.surfaceContainerHigh)
                    .foregroundStyle(palette.onSurface)
                    .clipShape(Capsule())

                    Button("Write about this") {
                        onUse(prompt)
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(palette.primary)
                    .foregroundStyle(palette.onPrimary)
                    .clipShape(Capsule())
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity)
            .background(palette.background.ignoresSafeArea())
            .navigationTitle("Need an idea?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .presentationDetents([.height(280)])
    }
}

private struct VoiceRecordSheetView: View {
    @Environment(\.journalPalette) private var palette
    @ObservedObject var recorder: VoiceRecorderController
    let onKeep: () -> Void
    let onCancel: () -> Void

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                ZStack {
                    Circle()
                        .fill(palette.errorContainer)
                        .frame(width: 72, height: 72)
                    Image(systemName: recorder.state == .recording ? "mic.fill" : "mic.slash.fill")
                        .font(.system(size: 32))
                        .foregroundStyle(palette.onErrorContainer)
                }
                .accessibilityHidden(true)
                if let err = recorder.errorMessage {
                    Text(err)
                        .font(.subheadline)
                        .foregroundStyle(palette.error)
                        .multilineTextAlignment(.center)
                } else {
                    Text(JournalFmt.duration(ms: recorder.elapsedMs))
                        .font(.largeTitle.weight(.bold).monospacedDigit())
                        .foregroundStyle(palette.onSurface)
                }

                HStack(spacing: 16) {
                    Button(recorder.errorMessage == nil ? "Discard" : "Close", action: onCancel)
                        .foregroundStyle(palette.onSurfaceVariant)
                        .frame(minHeight: 44)
                    if recorder.state != .idle {
                        Button(action: onKeep) {
                            Label(recorder.state == .recording ? "Stop and keep" : "Keep", systemImage: recorder.state == .recording ? "stop.fill" : "checkmark")
                                .fontWeight(.semibold)
                                .padding(.horizontal, 18)
                                .padding(.vertical, 10)
                                .background(palette.primary)
                                .foregroundStyle(palette.onPrimary)
                                .clipShape(Capsule())
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(24)
            .frame(maxWidth: .infinity)
            .background(palette.background.ignoresSafeArea())
            .navigationTitle(recorder.state == .recording ? "Recording…" : (recorder.state == .stopped ? "Recording stopped" : "Voice note"))
            .navigationBarTitleDisplayMode(.inline)
        }
        // Swiping it away by accident would lose the recording.
        .interactiveDismissDisabled()
        .presentationDetents([.height(320)])
    }
}
