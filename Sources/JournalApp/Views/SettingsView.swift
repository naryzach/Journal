import SwiftUI
import UniformTypeIdentifiers
#if canImport(JournalKit)
import JournalKit
#endif

public struct SettingsView: View {
    @EnvironmentObject var state: AppState

    @State private var showingExportSheet = false
    @State private var exportUrl: URL? = nil

    public init() {}

    public var body: some View {
        NavigationStack {
            Form {
                Section(header: Text("Notebooks")) {
                    ForEach(state.notebooks) { nb in
                        HStack {
                            let hex = UInt32(nb.color & 0xFFFFFFFF)
                            Circle()
                                .fill(Color(red: Double((hex >> 16) & 0xFF) / 255.0,
                                            green: Double((hex >> 8) & 0xFF) / 255.0,
                                            blue: Double(hex & 0xFF) / 255.0))
                                .frame(width: 12, height: 12)
                            Text(nb.name)
                            Spacer()
                            let count = state.entries.filter { $0.journalId == nb.id }.count
                            Text("\(count) entries")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }

                Section(header: Text("Templates")) {
                    ForEach(state.templates) { t in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(t.name)
                                .font(.body)
                            Text(t.title)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }

                Section(header: Text("Backup & Export")) {
                    Button {
                        prepareExport()
                    } label: {
                        Label("Export All Entries (JSON)", systemImage: "square.and.arrow.up")
                    }
                }

                Section(header: Text("About")) {
                    HStack {
                        Text("App")
                        Spacer()
                        Text("Journal for iOS")
                            .foregroundColor(.secondary)
                    }
                    HStack {
                        Text("Version")
                        Spacer()
                        Text("1.0.0 (Native Swift)")
                            .foregroundColor(.secondary)
                    }
                }
            }
            .navigationTitle("Settings")
            .sheet(isPresented: $showingExportSheet) {
                if let url = exportUrl {
                    ActivityShareView(activityItems: [url])
                }
            }
        }
    }

    private func prepareExport() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let payload = JournalDatabasePayload(
            notebooks: state.notebooks,
            entries: state.entries,
            habits: state.habits,
            habitRecords: state.habitRecords,
            templates: state.templates,
            activeNotebookId: state.selectedNotebookId
        )
        if let data = try? encoder.encode(payload) {
            let tempUrl = FileManager.default.temporaryDirectory.appendingPathComponent("Journal_Backup.json")
            try? data.write(to: tempUrl)
            self.exportUrl = tempUrl
            self.showingExportSheet = true
        }
    }
}

private struct ActivityShareView: UIViewControllerRepresentable {
    let activityItems: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
