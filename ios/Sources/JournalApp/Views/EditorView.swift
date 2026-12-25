import SwiftUI
#if canImport(JournalKit)
import JournalKit
#endif

public struct EditorView: View {
    @Environment(\.dismiss) var dismiss
    @EnvironmentObject var state: AppState

    let entry: JournalEntry?
    let template: JournalTemplate?

    @State private var journalId: String = "personal"
    @State private var title: String = ""
    @State private var bodyText: String = ""
    @State private var mood: Mood = .none
    @State private var starred: Bool = false
    @State private var tagsText: String = ""
    @State private var peopleText: String = ""
    @State private var placeName: String = ""
    @State private var weather: String = ""

    public init(entry: JournalEntry? = nil, template: JournalTemplate? = nil) {
        self.entry = entry
        self.template = template
    }

    private var currentWordCount: Int {
        JournalEntry.calculateWordCount(bodyText)
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Formatting helper bar
                formattingBar

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        // Title
                        TextField("Title", text: $title)
                            .font(.title2)
                            .fontWeight(.bold)

                        Divider()

                        // Mood and Star Bar
                        HStack(spacing: 12) {
                            Text("Mood:")
                                .font(.subheadline)
                                .foregroundColor(.secondary)

                            ForEach([Mood.awful, Mood.bad, Mood.okay, Mood.good, Mood.great], id: \.self) { m in
                                Text(m.emoji)
                                    .font(.title3)
                                    .padding(6)
                                    .background(mood == m ? Color.blue.opacity(0.2) : Color.clear)
                                    .clipShape(Circle())
                                    .onTapGesture {
                                        mood = (mood == m) ? .none : m
                                    }
                            }

                            Spacer()

                            Button {
                                starred.toggle()
                            } label: {
                                Image(systemName: starred ? "star.fill" : "star")
                                    .font(.title3)
                                    .foregroundColor(starred ? .yellow : .secondary)
                            }
                        }

                        // Body text editor
                        TextEditor(text: $bodyText)
                            .frame(minHeight: 260)
                            .font(.body)

                        Divider()

                        // Metadata fields
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text("Notebook:")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                Picker("Notebook", selection: $journalId) {
                                    ForEach(state.notebooks) { nb in
                                        Text(nb.name).tag(nb.id)
                                    }
                                }
                                .pickerStyle(.menu)
                            }

                            HStack {
                                Image(systemName: "tag")
                                    .foregroundColor(.secondary)
                                TextField("Tags (comma-separated, e.g. travel, thoughts)", text: $tagsText)
                                    .font(.subheadline)
                            }

                            HStack {
                                Image(systemName: "person.2")
                                    .foregroundColor(.secondary)
                                TextField("People (comma-separated, e.g. Sarah, Alex)", text: $peopleText)
                                    .font(.subheadline)
                            }
                        }
                    }
                    .padding()
                }

                // Word count footer
                HStack {
                    Text("\(currentWordCount) words")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Spacer()
                }
                .padding(.horizontal)
                .padding(.vertical, 8)
                .background(Color(UIColor.secondarySystemBackground))
            }
            .navigationTitle(entry != nil ? "Edit Entry" : "New Entry")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        saveEntry()
                        dismiss()
                    }
                    .disabled(bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear {
                populateFields()
            }
        }
    }

    private var formattingBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                Button("H1") { appendSnippet("# ") }
                Button("H2") { appendSnippet("## ") }
                Button(action: { appendSnippet("**bold**") }) {
                    Image(systemName: "bold")
                }
                Button(action: { appendSnippet("*italic*") }) {
                    Image(systemName: "italic")
                }
                Button(action: { appendSnippet("\n- ") }) {
                    Image(systemName: "list.bullet")
                }
                Button(action: { appendSnippet("\n1. ") }) {
                    Image(systemName: "list.number")
                }
                Button(action: { appendSnippet("\n> ") }) {
                    Image(systemName: "quote.opening")
                }
            }
            .font(.subheadline)
            .foregroundColor(.primary)
            .padding(.horizontal)
            .padding(.vertical, 6)
        }
        .background(Color(UIColor.secondarySystemBackground))
    }

    private func appendSnippet(_ snippet: String) {
        bodyText.append(snippet)
    }

    private func populateFields() {
        if let e = entry {
            journalId = e.journalId
            title = e.title
            bodyText = e.body
            mood = e.mood
            starred = e.starred
            tagsText = e.tags.joined(separator: ", ")
            peopleText = e.people.joined(separator: ", ")
            placeName = e.placeName
            weather = e.weather
        } else if let t = template {
            journalId = state.selectedNotebookId ?? state.notebooks.first?.id ?? "personal"
            title = t.title
            bodyText = t.body
            tagsText = t.tags.joined(separator: ", ")
        } else {
            journalId = state.selectedNotebookId ?? state.notebooks.first?.id ?? "personal"
        }
    }

    private func saveEntry() {
        let tagsList = tagsText.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let peopleList = peopleText.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }

        if let existing = entry {
            let updated = JournalEntry(
                id: existing.id,
                journalId: journalId,
                title: title,
                body: bodyText,
                createdAt: existing.createdAt,
                dayEpoch: existing.dayEpoch,
                hour: existing.hour,
                mood: mood,
                starred: starred,
                placeName: placeName,
                weather: weather,
                tags: tagsList,
                people: peopleList
            )
            state.saveEntry(updated)
        } else {
            let newE = JournalEntry(
                journalId: journalId,
                title: title,
                body: bodyText,
                mood: mood,
                starred: starred,
                placeName: placeName,
                weather: weather,
                tags: tagsList,
                people: peopleList
            )
            state.saveEntry(newE)
        }
    }
}
