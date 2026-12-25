import SwiftUI
#if canImport(JournalKit)
import JournalKit
#endif

public struct TimelineView: View {
    @EnvironmentObject var state: AppState
    @State private var searchText = ""

    public init() {}

    private var displayedEntries: [JournalEntry] {
        var list = state.filteredEntries
        if !searchText.trimmingCharacters(in: .whitespaces).isEmpty {
            let q = searchText.lowercased()
            list = list.filter {
                $0.title.lowercased().contains(q) ||
                $0.body.lowercased().contains(q) ||
                $0.tags.contains { $0.lowercased().contains(q) } ||
                $0.people.contains { $0.lowercased().contains(q) }
            }
        }
        return list.sorted { $0.createdAt > $1.createdAt }
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Notebook Chips Bar
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        NotebookChip(title: "All Entries", isSelected: state.selectedNotebookId == nil) {
                            state.selectNotebook(id: nil)
                        }

                        ForEach(state.notebooks) { nb in
                            NotebookChip(title: nb.name, colorHex: nb.color, isSelected: state.selectedNotebookId == nb.id) {
                                state.selectNotebook(id: nb.id)
                            }
                        }
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                }
                .background(Color(UIColor.secondarySystemBackground))

                // Entries List
                if displayedEntries.isEmpty {
                    emptyStateView
                } else {
                    List {
                        ForEach(displayedEntries) { entry in
                            EntryRowView(entry: entry)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    state.editingEntry = entry
                                }
                                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                    Button(role: .destructive) {
                                        state.deleteEntry(id: entry.id)
                                    } label: {
                                        Label("Delete", systemImage: "trash")
                                    }
                                }
                        }
                    }
                    .listStyle(.plain)
                    .searchable(text: $searchText, prompt: "Search memories, tags, people...")
                }
            }
            .navigationTitle("Journal")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button {
                            state.selectedTemplate = nil
                            state.showingEditor = true
                        } label: {
                            Label("Blank Entry", systemImage: "square.and.pencil")
                        }

                        if !state.templates.isEmpty {
                            Section("Templates") {
                                ForEach(state.templates) { t in
                                    Button(t.name) {
                                        state.selectedTemplate = t
                                        state.showingEditor = true
                                    }
                                }
                            }
                        }
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                    }
                }
            }
        }
    }

    private var emptyStateView: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "book.closed")
                .font(.system(size: 48))
                .foregroundColor(.secondary)
            Text("No Journal Entries")
                .font(.headline)
            Text("Tap the + button to capture your thoughts, memories, and reflections.")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Spacer()
        }
    }
}

private struct NotebookChip: View {
    let title: String
    var colorHex: Int64? = nil
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let hex = colorHex {
                    Circle()
                        .fill(Color(red: Double((hex >> 16) & 0xFF) / 255.0,
                                    green: Double((hex >> 8) & 0xFF) / 255.0,
                                    blue: Double(hex & 0xFF) / 255.0))
                        .frame(width: 8, height: 8)
                }
                Text(title)
                    .fontWeight(isSelected ? .semibold : .regular)
            }
            .font(.subheadline)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(isSelected ? Color.blue : Color(UIColor.tertiarySystemBackground))
            .foregroundColor(isSelected ? .white : .primary)
            .cornerRadius(16)
        }
    }
}

private struct EntryRowView: View {
    let entry: JournalEntry

    private var dateString: String {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f.string(from: Date(timeIntervalSince1970: Double(entry.createdAt) / 1000.0))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                if entry.mood != .none {
                    Text(entry.mood.emoji)
                        .font(.subheadline)
                }
                Text(entry.title.isEmpty ? "Untitled Entry" : entry.title)
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
                if entry.starred {
                    Image(systemName: "star.fill")
                        .foregroundColor(.yellow)
                        .font(.caption)
                }
                Text(dateString)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            if !entry.preview.isEmpty {
                Text(entry.preview)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .lineLimit(2)
            }

            HStack(spacing: 8) {
                Text("\(entry.wordCount) words")
                    .font(.caption2)
                    .foregroundColor(.secondary)

                ForEach(entry.tags.prefix(3), id: \.self) { t in
                    Text("#\(t)")
                        .font(.caption2)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.blue.opacity(0.1))
                        .foregroundColor(.blue)
                        .cornerRadius(4)
                }

                ForEach(entry.people.prefix(2), id: \.self) { p in
                    Text("@\(p)")
                        .font(.caption2)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.purple.opacity(0.1))
                        .foregroundColor(.purple)
                        .cornerRadius(4)
                }
            }
        }
        .padding(.vertical, 4)
    }
}
