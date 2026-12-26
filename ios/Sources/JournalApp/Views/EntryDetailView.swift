import SwiftUI
#if canImport(JournalKit)
import JournalKit
#endif

/// Dedicated Entry Reader (matches Android `EntryScreen.kt`):
/// rendered Markdown with interactive checkable task lists, photo gallery + pinch-zoom viewer,
/// audio playback rows, tappable PersonChip & TagChip filtered views, Share text/PDF,
/// Move journal, Duplicate, Favorite, Trash/Restore/Delete Forever.
public struct EntryDetailView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var backupService: BackupService
    @Environment(\.journalPalette) private var palette
    @Environment(\.writingStyle) private var writing
    @Environment(\.dismiss) private var dismiss

    let entryId: String

    @State private var showingMoveDialog = false
    @State private var confirmingTrash = false
    @State private var confirmingDeleteForever = false
    @State private var openPhoto: OpenPhoto? = nil
    @State private var shareItem: SharePayload? = nil
    @State private var problem: String? = nil

    private var entry: JournalEntry? {
        appState.repository.entry(id: entryId)
    }

    public init(entryId: String) {
        self.entryId = entryId
    }

    public var body: some View {
        Group {
            if let entry = entry {
                readerBody(entry)
            } else {
                EmptyStateView(icon: "doc.questionmark", title: "Entry not found", message: "This entry may have been deleted.")
            }
        }
        .background(palette.background.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $shareItem) { payload in
            ActivityShareSheet(items: payload.items)
        }
        .alert("That didn't work", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } }), presenting: problem) { _ in
            Button("OK", role: .cancel) {}
        } message: { Text($0) }
    }

    private func readerBody(_ entry: JournalEntry) -> some View {
        let nb = appState.notebook(for: entry.journalId)
        let photos = entry.photos
        let audio = entry.audioNotes

        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if entry.deletedAt != nil {
                    HStack(spacing: 8) {
                        Text("This entry is in the trash.")
                            .font(.subheadline)
                            .foregroundStyle(palette.onErrorContainer)
                        Spacer()
                        Button("Restore") {
                            appState.restoreEntries(ids: [entry.id])
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.onErrorContainer)
                        Button("Delete") {
                            confirmingDeleteForever = true
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.onErrorContainer)
                    }
                    .padding(12)
                    .background(palette.errorContainer)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }

                // Journal badge
                if let nb = nb {
                    HStack(spacing: 8) {
                        ColorDot(color: Color(argb: nb.color), size: 10)
                        Text(nb.name)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(palette.onSurfaceVariant)
                    }
                }

                // Full date & time
                VStack(alignment: .leading, spacing: 2) {
                    Text(JournalFmt.fullDate(epochDay: entry.dayEpoch))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.primary)
                    Text(JournalFmt.time(entry.createdAt, zoneId: entry.zoneId))
                        .font(.caption)
                        .foregroundStyle(palette.onSurfaceVariant)
                }

                // Title
                if !entry.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(entry.title)
                        .font(writing.font(size: 28, weight: .bold))
                        .foregroundStyle(palette.onSurface)
                        .padding(.top, 2)
                }

                // Mood, place, weather row
                if entry.mood != .none || !entry.placeName.isEmpty || !entry.weather.isEmpty {
                    FlowLayout(horizontalSpacing: 14, verticalSpacing: 6) {
                        if entry.mood != .none {
                            HStack(spacing: 5) {
                                VectorMoodIcon(mood: entry.mood, size: 19)
                                Text(entry.mood.label)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(palette.moodColor(entry.mood))
                            }
                        }
                        if !entry.placeName.isEmpty {
                            HStack(spacing: 4) {
                                Image(systemName: "mappin.and.ellipse").font(.caption)
                                Text(entry.placeName).font(.subheadline)
                            }
                            .foregroundStyle(palette.onSurfaceVariant)
                        }
                        if !entry.weather.isEmpty {
                            HStack(spacing: 4) {
                                Image(systemName: "sun.max").font(.caption)
                                Text(entry.weather).font(.subheadline)
                            }
                            .foregroundStyle(palette.onSurfaceVariant)
                        }
                    }
                }

                // Markdown body with interactive checkable task lists
                if !entry.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    MarkdownView(
                        entry.body,
                        onToggleTask: entry.deletedAt == nil ? { line in
                            appState.toggleTask(entryId: entry.id, line: line)
                        } : nil
                    )
                    .padding(.top, 6)
                }

                // Photos gallery
                if !photos.isEmpty {
                    let photoURLs = photos.map { appState.mediaURL(for: $0.fileName) }
                    if photos.count == 1 {
                        Button { openPhoto = OpenPhoto(index: 0) } label: {
                            PhotoThumbnailView(url: photoURLs[0], cornerRadius: 16)
                                .frame(maxWidth: .infinity)
                                .frame(height: 240)
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 6)
                    } else {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(Array(photoURLs.enumerated()), id: \.offset) { idx, url in
                                    Button { openPhoto = OpenPhoto(index: idx) } label: {
                                        PhotoThumbnailView(
                                            url: url, size: CGSize(width: 150, height: 150), cornerRadius: 14,
                                            label: "Photo \(idx + 1) of \(photoURLs.count)"
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .padding(.top, 6)
                    }
                }

                // Audio notes
                if !audio.isEmpty {
                    VStack(spacing: 8) {
                        ForEach(audio) { a in
                            AudioRowView(url: appState.mediaURL(for: a.fileName), durationMs: a.durationMs)
                        }
                    }
                    .padding(.top, 4)
                }

                // Tappable People chips
                if !entry.people.isEmpty {
                    FlowLayout(horizontalSpacing: 8, verticalSpacing: 8) {
                        ForEach(entry.people, id: \.self) { person in
                            NavigationLink { FilteredEntriesListView(target: .person(person)) } label: { PersonChip(person: person) }
                                .buttonStyle(.plain)
                        }
                    }
                    .padding(.top, 6)
                }

                // Tappable Tag chips
                if !entry.tags.isEmpty {
                    FlowLayout(horizontalSpacing: 8, verticalSpacing: 8) {
                        ForEach(entry.tags, id: \.self) { tag in
                            NavigationLink { FilteredEntriesListView(target: .tag(tag)) } label: { TagChip(tag: tag) }
                                .buttonStyle(.plain)
                        }
                    }
                    .padding(.top, 4)
                }

                // Footer word count + edited timestamp
                let words = Md.wordCount(entry.title + "\n" + entry.body)
                let editedSuffix = entry.updatedAt > 0 ? "  ·  edited \(JournalFmt.dateTime(entry.updatedAt, zoneId: entry.zoneId))" : ""
                Text("\(JournalFmt.count(words, "word"))\(editedSuffix)")
                    .font(.caption)
                    .foregroundStyle(palette.outline)
                    .padding(.top, 14)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .padding(.bottom, 40)
        }
        .toolbar {
            if entry.deletedAt == nil {
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    Button {
                        appState.toggleStar(entryId: entry.id)
                    } label: {
                        Image(systemName: entry.starred ? "star.fill" : "star")
                            .foregroundStyle(entry.starred ? palette.tertiary : palette.onSurfaceVariant)
                    }
                    .accessibilityLabel(entry.starred ? "Remove from favorites" : "Add to favorites")

                    Button {
                        appState.openEditor(for: entry)
                    } label: {
                        Image(systemName: "pencil")
                    }
                    .accessibilityLabel("Edit")

                    Menu {
                        Button {
                            let txt = appState.repository.renderPlainText(entry: entry)
                            shareItem = SharePayload(items: [txt])
                        } label: {
                            Label("Share text", systemImage: "square.and.arrow.up")
                        }

                        Button {
                            sharePdf(entry)
                        } label: {
                            Label("Share as PDF", systemImage: "doc.richtext")
                        }

                        if appState.notebooks.count > 1 {
                            Button {
                                showingMoveDialog = true
                            } label: {
                                Label("Move to journal", systemImage: "folder")
                            }
                        }

                        Button {
                            // Opened at once, or it would look as if nothing had happened.
                            if let copy = appState.duplicateEntry(id: entry.id) { appState.openEditor(for: copy) }
                        } label: {
                            Label("Duplicate", systemImage: "doc.on.doc")
                        }

                        Divider()

                        Button(role: .destructive) {
                            confirmingTrash = true
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .accessibilityLabel("More actions")
                    }
                }
            }
        }
        .fullScreenCover(item: $openPhoto) { open in
            PhotoViewerSheet(urls: photos.map { appState.mediaURL(for: $0.fileName) }, initialIndex: open.index)
        }
        .confirmationDialog("Move to journal", isPresented: $showingMoveDialog, titleVisibility: .visible) {
            ForEach(appState.notebooks) { n in
                Button(n.name) {
                    appState.moveEntries(ids: [entry.id], toJournalId: n.id)
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Move to trash?", isPresented: $confirmingTrash) {
            Button("Move to trash", role: .destructive) {
                appState.trashEntries(ids: [entry.id])
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You can bring it back from the trash within 30 days.")
        }
        .alert("Delete forever?", isPresented: $confirmingDeleteForever) {
            Button("Delete forever", role: .destructive) {
                appState.permanentlyDeleteEntries(ids: [entry.id])
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This entry, its photos and voice notes will be gone for good.")
        }
    }

    private func sharePdf(_ entry: JournalEntry) {
        Task {
            do {
                let title = entry.title.isEmpty ? "Journal \(EpochDay.isoString(for: entry.dayEpoch))" : entry.title
                shareItem = SharePayload(items: [try await backupService.sharePdf([entry], title: title)])
            } catch {
                problem = error.localizedDescription
            }
        }
    }
}

// MARK: - Filtered Entries List (for tapping TagChip or PersonChip)

public enum FilteredListTarget: Identifiable, Hashable {
    case tag(String)
    case person(String)

    public var id: String {
        switch self {
        case .tag(let t): return "tag:\(t)"
        case .person(let p): return "person:\(p)"
        }
    }

    public var title: String {
        switch self {
        case .tag(let t): return "#\(t)"
        case .person(let p): return p
        }
    }
}

public struct FilteredEntriesListView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.journalPalette) private var palette
    let target: FilteredListTarget

    private var matchingEntries: [JournalEntry] {
        appState.activeEntries.filter { e in
            switch target {
            case .tag(let t): return e.tags.contains { $0.lowercased() == t.lowercased() }
            case .person(let p): return e.people.contains { $0.lowercased() == p.lowercased() }
            }
        }
    }

    public init(target: FilteredListTarget) {
        self.target = target
    }

    public var body: some View {
        ScrollView {
            LazyVStack(spacing: 8) {
                if matchingEntries.isEmpty {
                    EmptyStateView(icon: "doc.text", title: "No entries", message: "No entries match \(target.title).")
                } else {
                    ForEach(matchingEntries) { entry in
                        let jc = appState.notebooks.count > 1 ? appState.notebook(for: entry.journalId).map { Color(argb: $0.color) } : nil
                        let thumb = entry.firstPhoto.map { appState.mediaURL(for: $0.fileName) }
                        NavigationLink {
                            EntryDetailView(entryId: entry.id)
                        } label: {
                            EntryCard(entry: entry, journalColor: jc, photoURL: thumb)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(16)
        }
        .background(palette.background.ignoresSafeArea())
        .navigationTitle(target.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Share Sheet Helper

public struct SharePayload: Identifiable {
    public let id = UUID()
    public let items: [Any]
}

public struct ActivityShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    public func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    public func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
