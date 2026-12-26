import SwiftUI
import UniformTypeIdentifiers
#if canImport(JournalKit)
import JournalKit
#endif

/// The journal as a file: taking it out, and bringing backups and texts in.
public struct DataView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var backupService: BackupService
    @Environment(\.journalPalette) private var palette

    @State private var shareItem: SharePayload?
    @State private var showingImporter = false
    /// A copy of the chosen file, waiting for the user to say what to do with it.
    @State private var chosen: Chosen?
    @State private var locked: LockedFile?
    @State private var notice: Notice?

    private struct Chosen {
        let url: URL
        let name: String
    }

    public init() {}

    public var body: some View {
        List {
            if let job = backupService.job {
                HStack(spacing: 8) {
                    ProgressView()
                    Text(job).foregroundStyle(palette.onSurface)
                }
                .listRowBackground(palette.surfaceContainer)
            } else if let notice {
                NoticeText(notice)
                    .listRowBackground(palette.surfaceContainer)
            }

            Section {
                row("archivebox", "Full backup", "Everything, with photos and voice notes (.zip)") { export(.backup(encrypted: false)) }
                row("lock.doc", "Encrypted backup", "Opens only with your backup passphrase") {
                    if KeychainStore.get(.backupPassphrase).isEmpty {
                        notice = Notice(text: "Choose a passphrase on the Backup page first, under Encryption.", isError: true)
                    } else {
                        export(.backup(encrypted: true))
                    }
                }
                row("doc.richtext", "PDF", "A book of your journal, with the photos") { export(.pdf) }
                row("doc.plaintext", "Markdown", "One text file with the formatting (.md)") { export(.markdown) }
                row("text.alignleft", "Plain text", "Readable in any text editor (.txt)") { export(.plainText) }
            } header: {
                Text("Export")
            }
            .listRowBackground(palette.surfaceContainer)

            Section {
                row("square.and.arrow.down", "Import a file", "A backup of Journal for iPhone or Android, or a text") { showingImporter = true }
            } header: {
                Text("Import")
            } footer: {
                Text("Importing the same backup twice doesn't make entries appear twice.")
            }
            .listRowBackground(palette.surfaceContainer)
        }
        .scrollContentBackground(.hidden)
        .background(palette.background.ignoresSafeArea())
        .navigationTitle("Import & export")
        .sheet(item: $shareItem) { payload in
            ActivityShareSheet(items: payload.items)
        }
        // Encrypted backups have an ending that no app has claimed, so every file can be chosen.
        .fileImporter(isPresented: $showingImporter, allowedContentTypes: [.item]) { choose($0) }
        .confirmationDialog(
            "Import \(chosen?.name ?? "")",
            isPresented: Binding(get: { chosen != nil }, set: { if !$0 { chosen = nil } }), titleVisibility: .visible, presenting: chosen
        ) { file in
            Button("Add what is missing here") { takeOver(file, .merge) }
            Button("Replace everything", role: .destructive) { takeOver(file, .replace) }
            Button("Cancel", role: .cancel) { try? FileManager.default.removeItem(at: file.url) }
        } message: { _ in
            Text("Adding keeps the newer version of each entry. Replacing first deletes everything that is in the journal on this phone.")
        }
        .passphrasePrompt($locked) { notice = $0 }
    }

    private func row(_ icon: String, _ title: String, _ sub: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .foregroundStyle(palette.primary)
                    .frame(width: 24)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(palette.onSurface)
                    Text(sub).font(.caption).foregroundStyle(palette.onSurfaceVariant)
                }
            }
            .padding(.vertical, 2)
        }
        .disabled(backupService.job != nil)
    }

    private func export(_ kind: BackupService.Export) {
        var needsEntries = true
        if case .backup = kind { needsEntries = false }
        if needsEntries, appState.activeEntries.isEmpty {
            notice = Notice(text: "There are no entries to export yet.", isError: true)
            return
        }
        notice = nil
        Task {
            do {
                shareItem = SharePayload(items: [try await backupService.export(kind)])
            } catch {
                notice = Notice(text: "The export failed. \(error.localizedDescription)", isError: true)
            }
        }
    }

    // MARK: - Import

    private func choose(_ result: Result<URL, Error>) {
        notice = nil
        do {
            let url = try result.get()
            let copy = JournalRepository.temporaryFile("import")
            let name = url.lastPathComponent
            Task {
                do {
                    // The app may only read the file for now, and it may still have to come from iCloud.
                    try await backupService.run("Reading the file…") {
                        let isOpen = url.startAccessingSecurityScopedResource()
                        defer { if isOpen { url.stopAccessingSecurityScopedResource() } }
                        try FileManager.default.copyItem(at: url, to: copy)
                    }
                    let file = Chosen(url: copy, name: name)
                    if ["md", "markdown", "txt"].contains(url.pathExtension.lowercased()) { takeOver(file, .merge) } else { chosen = file }
                } catch {
                    notice = Notice(text: "The file could not be read. \(error.localizedDescription)", isError: true)
                }
            }
        } catch {
            notice = Notice(text: "The file could not be read. \(error.localizedDescription)", isError: true)
        }
    }

    private func takeOver(_ file: Chosen, _ mode: ImportMode) {
        Task {
            if let result = await backupService.takeOver(file.url, mode: mode, name: file.name) {
                notice = result
            } else {
                locked = LockedFile(url: file.url, mode: mode)
            }
        }
    }
}
