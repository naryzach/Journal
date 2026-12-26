import SwiftUI
#if canImport(JournalKit)
import JournalKit
#endif

private struct MonthSection: Identifiable {
    let id: Int
    let label: String
    let entries: [JournalEntry]
}

public struct TimelineView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.journalPalette) private var palette
    @Environment(\.writingStyle) private var writing

    @State private var isSearching = false
    @State private var showingFilters = false
    @State private var selectedIds: Set<String> = []
    @State private var showingBatchMove = false
    @State private var confirmingBatchDelete = false
    @State private var openBackupFromNudge = false
    @State private var openEntryId: String? = nil
    @FocusState private var isTyping: Bool

    private var isSelecting: Bool { !selectedIds.isEmpty }
    private var hasQueryOrFilter: Bool {
        !appState.searchQuery.trimmingCharacters(in: .whitespaces).isEmpty || appState.filter.isFiltering
    }

    private var groupedSections: [MonthSection] {
        var result: [MonthSection] = []
        var currentKey: Int? = nil
        var bucket: [JournalEntry] = []
        var currentLabel = ""

        for e in appState.filteredEntries {
            let (y, m, _) = EpochDay.components(for: e.dayEpoch)
            let key = y * 100 + m
            if key != currentKey {
                if let k = currentKey, !bucket.isEmpty {
                    result.append(MonthSection(id: k, label: currentLabel, entries: bucket))
                }
                currentKey = key
                currentLabel = JournalFmt.monthYear(year: y, month: m)
                bucket = [e]
            } else {
                bucket.append(e)
            }
        }
        if let k = currentKey, !bucket.isEmpty {
            result.append(MonthSection(id: k, label: currentLabel, entries: bucket))
        }
        return result
    }

    public init() {}

    public var body: some View {
        NavigationStack {
            ZStack(alignment: .bottomTrailing) {
                palette.background.ignoresSafeArea()

                VStack(spacing: 0) {
                    // They stay while entries are chosen: without them the list would jump under the finger.
                    Group {
                        if isSearching { searchBar }
                        if appState.notebooks.count > 1 { notebookStrip }
                    }
                    .disabled(isSelecting)
                    .opacity(isSelecting ? 0.4 : 1)
                    if hasQueryOrFilter {
                        activeFiltersBar
                    }

                    if appState.filteredEntries.isEmpty {
                        ScrollView {
                            if hasQueryOrFilter {
                                EmptyStateView(
                                    icon: "magnifyingglass",
                                    title: "Nothing found",
                                    message: "No entries match. Try fewer words or clear the filters.",
                                    actionTitle: "Clear search and filters"
                                ) {
                                    appState.searchQuery = ""
                                    appState.filter = EntryFilter()
                                }
                            } else {
                                EmptyStateView(
                                    icon: "book.closed",
                                    title: appState.selectedNotebookId == nil ? "Your journal is empty" : "Nothing in this journal yet",
                                    message: "Write a line, a page, or just how the day felt. It stays on this device unless you set up a backup.",
                                    actionTitle: "Write your first entry"
                                ) {
                                    appState.openNewEntry(journalId: appState.selectedNotebookId)
                                }
                            }
                        }
                    } else {
                        timelineList
                    }
                }

                // Undo toast
                if let ids = appState.undoTrashIds {
                    HStack {
                        Text("Moved \(JournalFmt.count(ids.count, "entry")) to trash")
                            .font(.subheadline)
                            .foregroundStyle(palette.onPrimary)
                        Spacer()
                        Button("Undo") {
                            appState.undoLastTrash()
                        }
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(palette.primaryContainer)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(palette.onSurface)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .shadow(radius: 6, y: 3)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 76)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                // Floating "Write" FAB
                if !isSelecting && !isTyping {
                    Button {
                        appState.openNewEntry(journalId: appState.selectedNotebookId)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "pencil")
                                .font(.system(size: 16, weight: .semibold))
                            Text("Write")
                                .font(.subheadline.weight(.semibold))
                        }
                        .foregroundStyle(palette.onPrimary)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 14)
                        .background(palette.primary)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .shadow(color: .black.opacity(0.18), radius: 8, y: 4)
                    }
                    .padding(.trailing, 18)
                    .padding(.bottom, 16)
                }
            }
            .navigationTitle(isSelecting ? "\(selectedIds.count) selected" : "Journal")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                if isSelecting {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button("Cancel") { selectedIds.removeAll() }
                    }
                    ToolbarItemGroup(placement: .navigationBarTrailing) {
                        if appState.notebooks.count > 1 {
                            Button {
                                showingBatchMove = true
                            } label: {
                                Image(systemName: "folder")
                            }
                            .accessibilityLabel("Move to a journal")
                        }
                        Button(role: .destructive) {
                            confirmingBatchDelete = true
                        } label: {
                            Image(systemName: "trash")
                                .foregroundStyle(palette.error)
                        }
                        .accessibilityLabel("Delete")
                    }
                } else {
                    ToolbarItemGroup(placement: .navigationBarTrailing) {
                        Button {
                            withAnimation { isSearching.toggle() }
                            if !isSearching { appState.searchQuery = "" }
                        } label: {
                            Image(systemName: isSearching ? "xmark" : "magnifyingglass")
                        }
                        .accessibilityLabel(isSearching ? "Close the search" : "Search")
                        Button {
                            showingFilters = true
                        } label: {
                            ZStack(alignment: .topTrailing) {
                                Image(systemName: "line.3.horizontal.decrease.circle")
                                if appState.filter.activeCount > 0 {
                                    Text("\(appState.filter.activeCount)")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(palette.onPrimary)
                                        .padding(3)
                                        .background(palette.primary)
                                        .clipShape(Circle())
                                        .offset(x: 6, y: -5)
                                }
                            }
                        }
                        .accessibilityLabel(appState.filter.activeCount > 0 ? "Filter, \(appState.filter.activeCount) on" : "Filter")
                    }
                }
            }
            .sheet(isPresented: $showingFilters) {
                FilterSheetView(filter: $appState.filter, allTags: appState.tagCounts.map(\.tag))
                    .journalTheme(appState.settings)
            }
            .sheet(isPresented: $openBackupFromNudge) {
                NavigationStack {
                    BackupView()
                }
                .environmentObject(appState)
                .environmentObject(appState.backupService)
                .journalTheme(appState.settings)
            }
            .navigationDestination(isPresented: Binding(get: { openEntryId != nil }, set: { if !$0 { openEntryId = nil } })) {
                if let openEntryId { EntryDetailView(entryId: openEntryId) }
            }
            .confirmationDialog("Move \(JournalFmt.count(selectedIds.count, "entry")) to…", isPresented: $showingBatchMove, titleVisibility: .visible) {
                ForEach(appState.notebooks) { nb in
                    Button(nb.name) {
                        appState.moveEntries(ids: Array(selectedIds), toJournalId: nb.id)
                        selectedIds.removeAll()
                    }
                }
                Button("Cancel", role: .cancel) {}
            }
            .alert("Delete \(JournalFmt.count(selectedIds.count, "entry"))?", isPresented: $confirmingBatchDelete) {
                Button("Delete", role: .destructive) {
                    appState.trashEntries(ids: Array(selectedIds))
                    selectedIds.removeAll()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("They go to the trash and are removed for good after 30 days.")
            }
        }
    }

    // MARK: - Subviews

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(palette.onSurfaceVariant)
            TextField("Search entries, #tags, people…", text: $appState.searchQuery)
                .accessibilityLabel("Search")
                .focused($isTyping)
                .onAppear { isTyping = true }
                .submitLabel(.search)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !appState.searchQuery.isEmpty {
                Button {
                    appState.searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(palette.onSurfaceVariant)
                        .frame(width: 32, height: 28)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Clear the search")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(palette.surfaceContainerHigh)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }

    private var notebookStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                notebookPill(title: "All", color: nil, isSelected: appState.selectedNotebookId == nil) {
                    appState.selectNotebook(id: nil)
                }
                ForEach(appState.notebooks) { nb in
                    notebookPill(title: nb.name, color: Color(argb: nb.color), isSelected: appState.selectedNotebookId == nb.id) {
                        appState.selectNotebook(id: appState.selectedNotebookId == nb.id ? nil : nb.id)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
        }
    }

    private func notebookPill(title: String, color: Color?, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let c = color { ColorDot(color: c, size: 8) }
                Text(title)
                    .font(.caption.weight(.medium))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(isSelected ? palette.primaryContainer : palette.surfaceContainerHigh)
            .foregroundStyle(isSelected ? palette.onPrimaryContainer : palette.onSurfaceVariant)
            .clipShape(Capsule())
            .contentShape(Capsule().inset(by: -6))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var activeFiltersBar: some View {
        FlowLayout(horizontalSpacing: 8, verticalSpacing: 6) {
            if !appState.searchQuery.trimmingCharacters(in: .whitespaces).isEmpty {
                Text("“\(appState.searchQuery.trimmingCharacters(in: .whitespaces))”")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.primary)
            }
            if !appState.filter.moods.isEmpty {
                let text = appState.filter.moods.sorted { $0.rawValue < $1.rawValue }.map(\.label).joined(separator: "/")
                Text(text).font(.caption.weight(.semibold)).foregroundStyle(palette.primary)
            }
            if appState.filter.starredOnly {
                Text("Favorites").font(.caption.weight(.semibold)).foregroundStyle(palette.primary)
            }
            if appState.filter.withPhotos {
                Text("With photos").font(.caption.weight(.semibold)).foregroundStyle(palette.primary)
            }
            if appState.filter.fromDay != nil || appState.filter.toDay != nil {
                let bits = [
                    appState.filter.fromDay.map { "from " + JournalFmt.date(EpochDay.millis($0)) },
                    appState.filter.toDay.map { "until " + JournalFmt.date(EpochDay.millis($0)) },
                ].compactMap { $0 }.joined(separator: " ")
                Text(bits).font(.caption.weight(.semibold)).foregroundStyle(palette.primary)
            }
            ForEach(Array(appState.filter.tags).sorted(), id: \.self) { t in
                TagChip(tag: t, selected: true, showRemove: true) {
                    appState.filter.tags.remove(t)
                }
            }
            if appState.filter.isFiltering {
                Button("Clear filters") {
                    appState.filter = EntryFilter()
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(palette.onSurfaceVariant)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }

    private var timelineList: some View {
        ScrollView {
            LazyVStack(spacing: 8, pinnedViews: [.sectionHeaders]) {
                if !hasQueryOrFilter {
                    if !appState.backupSettings.anyActive && appState.activeEntries.count >= 3 && !appState.settings.backupNudgeDismissed {
                        backupNudgeCard
                    }
                    if appState.settings.showPrompts {
                        promptCard
                    }
                    if !appState.onThisDay.isEmpty {
                        onThisDayCard
                    }
                }

                ForEach(groupedSections) { section in
                    Section {
                        ForEach(section.entries) { entry in
                            let jc: Color? = (appState.selectedNotebookId == nil && appState.notebooks.count > 1)
                                ? appState.notebook(for: entry.journalId).map { Color(argb: $0.color) }
                                : nil
                            let thumbURL = entry.firstPhoto.map { appState.mediaURL(for: $0.fileName) }

                            // A tap opens the entry, a long press starts choosing several.
                            EntryCard(entry: entry, journalColor: jc, photoURL: thumbURL, selected: selectedIds.contains(entry.id))
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    if isSelecting { toggleSelect(entry.id) } else { openEntryId = entry.id }
                                }
                                .onLongPressGesture(minimumDuration: 0.45) {
                                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                    toggleSelect(entry.id)
                                }
                                .accessibilityElement(children: .combine)
                                .accessibilityAddTraits(selectedIds.contains(entry.id) ? [.isButton, .isSelected] : .isButton)
                                .accessibilityAction(named: "Select") { toggleSelect(entry.id) }
                        }
                    } header: {
                        HStack {
                            Text(section.label)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(palette.primary)
                            Spacer()
                            Text(JournalFmt.count(section.entries.count, "entry"))
                                .font(.caption)
                                .foregroundStyle(palette.onSurfaceVariant)
                        }
                        .padding(.vertical, 8)
                        .background(palette.background)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 96)
        }
        .scrollDismissesKeyboard(.immediately)
        // Another choice of entries starts at the top.
        .id("\(appState.searchQuery)|\(appState.filter)|\(appState.selectedNotebookId ?? "")")
    }

    private var promptCard: some View {
        AppCard(color: palette.primaryContainer) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "lightbulb.fill")
                        .font(.subheadline)
                        .foregroundStyle(palette.onPrimaryContainer)
                    Text("Something to write about")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.onPrimaryContainer)
                    Spacer()
                    Button {
                        appState.cyclePrompt()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.subheadline)
                            .foregroundStyle(palette.onPrimaryContainer)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .padding(-12)
                    .accessibilityLabel("Another idea")
                }
                Text(appState.dailyPrompt)
                    .font(writing.font(size: 16))
                    .foregroundStyle(palette.onPrimaryContainer)
                Button("Write about this") {
                    appState.openNewEntry(journalId: appState.selectedNotebookId, prompt: appState.dailyPrompt)
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(palette.primary)
                .padding(.top, 2)
            }
            .padding(16)
        }
    }

    private var backupNudgeCard: some View {
        AppCard(color: palette.tertiaryContainer) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "icloud.slash")
                    .font(.title3)
                    .foregroundStyle(palette.onTertiaryContainer)
                    .padding(.top, 2)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Your journal only lives on this device")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.onTertiaryContainer)
                    Text("Lose the device, lose the journal. Back it up to a NAS or folder in a minute.")
                        .font(.caption)
                        .foregroundStyle(palette.onTertiaryContainer)
                    HStack(spacing: 16) {
                        Button("Set up backup") {
                            openBackupFromNudge = true
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.tertiary)
                        Button("Not now") {
                            appState.updateSettings { $0.backupNudgeDismissed = true }
                        }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(palette.onTertiaryContainer.opacity(0.8))
                    }
                    .padding(.top, 4)
                }
            }
            .padding(14)
        }
    }

    private var onThisDayCard: some View {
        AppCard {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.subheadline)
                        .foregroundStyle(palette.primary)
                    Text("On this day")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.primary)
                }
                ForEach(Array(appState.onThisDay.prefix(4))) { e in
                    let (y, _, _) = EpochDay.components(for: e.dayEpoch)
                    NavigationLink {
                        EntryDetailView(entryId: e.id)
                    } label: {
                        HStack(spacing: 10) {
                            Text(String(y))
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(palette.onSurface)
                            Text(e.title.isEmpty ? (e.preview.isEmpty ? "Photo" : e.preview) : e.title)
                                .font(.subheadline)
                                .foregroundStyle(palette.onSurface)
                                .lineLimit(2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            VectorMoodIcon(mood: e.mood, size: 15)
                        }
                        .padding(.vertical, 3)
                    }
                    .buttonStyle(.plain)
                }
                if appState.onThisDay.count > 4 {
                    Text("+\(appState.onThisDay.count - 4) more")
                        .font(.caption)
                        .foregroundStyle(palette.onSurfaceVariant)
                }
            }
            .padding(14)
        }
    }

    private func toggleSelect(_ id: String) {
        if selectedIds.contains(id) {
            selectedIds.remove(id)
        } else {
            selectedIds.insert(id)
        }
    }
}

// MARK: - Filter Sheet

private struct FilterSheetView: View {
    @Environment(\.journalPalette) private var palette
    @Environment(\.dismiss) private var dismiss
    @Binding var filter: EntryFilter
    let allTags: [String]

    @State private var useFromDate: Bool
    @State private var useToDate: Bool
    @State private var fromDate: Date
    @State private var toDate: Date

    init(filter: Binding<EntryFilter>, allTags: [String]) {
        self._filter = filter
        self.allTags = allTags
        self._useFromDate = State(initialValue: filter.wrappedValue.fromDay != nil)
        self._useToDate = State(initialValue: filter.wrappedValue.toDay != nil)
        self._fromDate = State(initialValue: filter.wrappedValue.fromDay.map { EpochDay.date(for: $0) } ?? Date())
        self._toDate = State(initialValue: filter.wrappedValue.toDay.map { EpochDay.date(for: $0) } ?? Date())
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // Moods
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Mood")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(palette.primary)
                        HStack(spacing: 10) {
                            ForEach(Mood.ratedCases, id: \.self) { m in
                                let on = filter.moods.contains(m)
                                Button {
                                    if on { filter.moods.remove(m) } else { filter.moods.insert(m) }
                                } label: {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .fill(on ? palette.primaryContainer : palette.surfaceContainerHigh)
                                        VectorMoodIcon(mood: m, size: 22)
                                    }
                                    .frame(width: 48, height: 44)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(m.label)
                                .accessibilityAddTraits(on ? .isSelected : [])
                            }
                        }
                    }

                    // Show toggles
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Show")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(palette.primary)
                        HStack(spacing: 10) {
                            filterToggleChip("Favorites", icon: "star.fill", selected: filter.starredOnly) {
                                filter.starredOnly.toggle()
                            }
                            filterToggleChip("With photos", icon: "photo", selected: filter.withPhotos) {
                                filter.withPhotos.toggle()
                            }
                        }
                    }

                    // Dates
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Date range")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(palette.primary)
                        Toggle("From date", isOn: $useFromDate)
                            .onChange(of: useFromDate) { on in
                                filter.fromDay = on ? EpochDay.from(date: fromDate) : nil
                            }
                        if useFromDate {
                            DatePicker("Start", selection: $fromDate, displayedComponents: .date)
                                .onChange(of: fromDate) { d in
                                    filter.fromDay = EpochDay.from(date: d)
                                    // The end moves along, or nothing could be found.
                                    if useToDate, toDate < d { toDate = d }
                                }
                        }
                        Toggle("To date", isOn: $useToDate)
                            .onChange(of: useToDate) { on in
                                filter.toDay = on ? EpochDay.from(date: toDate) : nil
                            }
                        if useToDate {
                            DatePicker("End", selection: $toDate, displayedComponents: .date)
                                .onChange(of: toDate) { d in
                                    filter.toDay = EpochDay.from(date: d)
                                    if useFromDate, fromDate > d { fromDate = d }
                                }
                        }
                    }

                    // Multi-tag AND
                    if !allTags.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Tags (entries with all selected)")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(palette.primary)
                            FlowLayout(horizontalSpacing: 8, verticalSpacing: 8) {
                                ForEach(Array(allTags.prefix(40)), id: \.self) { t in
                                    TagChip(tag: t, selected: filter.tags.contains(t)) {
                                        if filter.tags.contains(t) { filter.tags.remove(t) }
                                        else { filter.tags.insert(t) }
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(20)
            }
            .background(palette.background.ignoresSafeArea())
            .navigationTitle("Filter")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    if filter.isFiltering {
                        Button("Clear all") {
                            filter = EntryFilter()
                            useFromDate = false
                            useToDate = false
                        }
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
    }

    private func filterToggleChip(_ label: String, icon: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.caption)
                Text(label).font(.caption.weight(.medium))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(selected ? palette.primaryContainer : palette.surfaceContainerHigh)
            .foregroundStyle(selected ? palette.onPrimaryContainer : palette.onSurfaceVariant)
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
