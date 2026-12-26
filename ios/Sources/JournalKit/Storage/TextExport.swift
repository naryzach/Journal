import Foundation

// MARK: - Plain Text & Markdown Export / Import

public extension JournalRepository {
    func renderPlainText(entry: JournalEntry) -> String {
        var lines: [String] = []
        lines.append(JournalFmt.fullDate(epochDay: entry.dayEpoch) + " · " + JournalFmt.time(entry.createdAt, zoneId: entry.zoneId))
        if !entry.title.isEmpty { lines.append(entry.title) }
        var meta: [String] = []
        if entry.mood != .none { meta.append("Mood: \(entry.mood.label)") }
        if !entry.placeName.isEmpty { meta.append(entry.placeName) }
        if !entry.weather.isEmpty { meta.append(entry.weather) }
        if !meta.isEmpty { lines.append(meta.joined(separator: " · ")) }
        if !entry.body.isEmpty {
            lines.append("")
            lines.append(Md.plain(entry.body))
        }
        if !entry.people.isEmpty {
            lines.append("")
            lines.append("People: " + entry.people.joined(separator: ", "))
        }
        if !entry.tags.isEmpty {
            lines.append("Tags: " + entry.tags.map { "#\($0)" }.joined(separator: " "))
        }
        return lines.joined(separator: "\n")
    }

    private func newestFirst(_ data: JournalDatabasePayload) -> [JournalEntry] {
        data.entries.filter { $0.deletedAt == nil }.sorted { $0.createdAt > $1.createdAt }
    }

    func exportMarkdownBundle() -> String {
        let data = snapshot
        let names = Dictionary(data.notebooks.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        return newestFirst(data).map { e in
            var header = "---\n"
            header += "date: \(EpochDay.isoString(for: e.dayEpoch))\n"
            header += "journal: \(names[e.journalId] ?? "Personal")\n"
            if e.mood != .none { header += "mood: \(e.mood.label)\n" }
            if !e.people.isEmpty { header += "people: [\(e.people.joined(separator: ", "))]\n" }
            if !e.tags.isEmpty { header += "tags: [\(e.tags.joined(separator: ", "))]\n" }
            if !e.placeName.isEmpty { header += "place: \(e.placeName)\n" }
            if !e.weather.isEmpty { header += "weather: \(e.weather)\n" }
            header += "---\n\n"
            let title = e.title.isEmpty ? "" : "# \(e.title)\n\n"
            return header + title + e.body
        }.joined(separator: "\n\n---\n\n")
    }

    func exportPlainTextBundle() -> String {
        newestFirst(snapshot).map { renderPlainText(entry: $0) }
            .joined(separator: "\n\n========================================\n\n")
    }

    /// Imports a Markdown or plain-text document as a new journal entry.
    @discardableResult
    func importMarkdownOrText(fileName: String, content: String) -> ImportReport {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ImportReport() }

        var title = (fileName as NSString).deletingPathExtension
        var body = trimmed
        let lines = trimmed.components(separatedBy: .newlines)
        if let first = lines.first, first.hasPrefix("# ") {
            title = String(first.dropFirst(2)).trimmingCharacters(in: .whitespaces)
            body = lines.dropFirst().joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let notebooks = self.notebooks.sorted { $0.sortOrder < $1.sortOrder }
        let chosen = appSettings.defaultJournalId
        let entry = JournalEntry(
            journalId: notebooks.contains { $0.id == chosen } ? chosen : notebooks.first?.id ?? "personal",
            title: title,
            body: body,
            tags: Md.hashtags(body)
        )
        saveEntry(entry)
        return ImportReport(added: 1)
    }
}
