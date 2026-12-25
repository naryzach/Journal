import SwiftUI
#if canImport(JournalKit)
import JournalKit
#endif

/// More hub matching Android `MoreScreen.kt`:
/// Writing (Journals, People, Tags, Templates, Reminders),
/// Protect (App lock, Backup),
/// Your data (Import & export, Trash),
/// App (Appearance & writing, About).
public struct MoreView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.journalPalette) private var palette

    public init() {}

    public var body: some View {
        NavigationStack {
            List {
                Section("Writing") {
                    NavigationLink {
                        JournalsSettingsView()
                    } label: {
                        moreRow(icon: "book.closed", title: "Journals", summary: JournalFmt.count(appState.notebooks.count, "journal"))
                    }
                    NavigationLink {
                        PeopleSettingsView()
                    } label: {
                        moreRow(icon: "person", title: "People", summary: "\(appState.peopleCounts.count) mentioned")
                    }
                    NavigationLink {
                        TagsSettingsView()
                    } label: {
                        moreRow(icon: "tag", title: "Tags", summary: "\(appState.tagCounts.count) in use")
                    }
                    NavigationLink {
                        TemplatesSettingsView()
                    } label: {
                        moreRow(icon: "doc.text.badge.plus", title: "Templates", summary: "Daily reflection, gratitude, weekly review and your own")
                    }
                    NavigationLink {
                        RemindersSettingsView()
                    } label: {
                        moreRow(icon: "alarm", title: "Reminders", summary: reminderSummary)
                    }
                }
                .listRowBackground(palette.surfaceContainer)

                Section("Protect") {
                    NavigationLink {
                        SecuritySettingsView()
                    } label: {
                        moreRow(icon: "lock", title: "App lock", summary: appState.settings.lockMode.label)
                    }
                    NavigationLink {
                        BackupView()
                    } label: {
                        moreRow(icon: "icloud.and.arrow.up", title: "Backup", summary: appState.backupSettings.summaryDescription)
                    }
                }
                .listRowBackground(palette.surfaceContainer)

                Section("Your data") {
                    NavigationLink {
                        DataView()
                    } label: {
                        moreRow(icon: "arrow.up.arrow.down.circle", title: "Import & export", summary: "PDF, Markdown, plain text, full backup files")
                    }
                    NavigationLink {
                        TrashView()
                    } label: {
                        let tc = appState.trashedEntries.count
                        moreRow(icon: "trash", title: "Trash", summary: tc == 0 ? "Empty" : "\(JournalFmt.count(tc, "entry")), removed after 30 days")
                    }
                }
                .listRowBackground(palette.surfaceContainer)

                Section("App") {
                    NavigationLink {
                        AppearanceSettingsView()
                    } label: {
                        moreRow(icon: "paintpalette", title: "Appearance & writing", summary: "Theme, text size, serif font, week start, weather")
                    }
                    NavigationLink {
                        AboutSettingsView()
                    } label: {
                        let ver = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.1.4"
                        moreRow(icon: "info.circle", title: "About", summary: "v\(ver) • Private & offline-first")
                    }
                }
                .listRowBackground(palette.surfaceContainer)
            }
            .scrollContentBackground(.hidden)
            .background(palette.background.ignoresSafeArea())
            .navigationTitle("More")
        }
    }

    private var reminderSummary: String {
        if appState.settings.reminderEnabled {
            var comps = DateComponents()
            comps.hour = appState.settings.reminderHour
            comps.minute = appState.settings.reminderMinute
            let d = Calendar.current.date(from: comps) ?? Date()
            let f = DateFormatter()
            f.timeStyle = .short
            return "Writing at \(f.string(from: d)), plus habits"
        }
        return "Writing & habits"
    }

    private func moreRow(icon: String, title: String, summary: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 18))
                .foregroundStyle(palette.primary)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body)
                    .foregroundStyle(palette.onSurface)
                Text(summary)
                    .font(.caption)
                    .foregroundStyle(palette.onSurfaceVariant)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 3)
    }
}
