import SwiftUI
import UniformTypeIdentifiers
#if canImport(JournalKit)
import JournalKit
#endif

/// Import & Export Screen matching Android `DataScreen.kt`:
/// - Export full backup (.zip or encrypted .zip.enc), PDF book, Markdown bundle, Plain-text bundle
/// - Import backup archive (.zip / .zip.enc / .json) with Merge or Replace, or Markdown/Text file
public struct DataView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var backupService: BackupService
    @Environment(\.journalPalette) private var palette

    @State private var shareItem: SharePayload? = nil
    @State private var showingImporter = false
    @State private var importMode: ImportMode = .merge
    @State private var statusMessage: String? = nil
    @State private var pendingEncryptedData: Data? = nil
    @State private var decryptPassphrase: String = ""

    public init() {}

    public var body: some View {
        List {
            if let status = statusMessage {
                Section {
                    Text(status)
                        .font(.subheadline)
                        .foregroundStyle(palette.primary)
                }
                .listRowBackground(palette.primaryContainer.opacity(0.4))
            }

            Section("Export") {
                Button {
                    exportFullZip(encrypted: false)
                } label: {
                    dataRow("archivebox", "Full backup (.zip)", "All entries, habits, templates, and media")
                }

                Button {
                    exportFullZip(encrypted: true)
                } label: {
                    dataRow("lock.doc", "Encrypted backup (.zip.enc)", "Uses your configured backup passphrase")
                }

                Button {
                    exportPDF()
                } label: {
                    dataRow("doc.richtext", "Export as PDF", "Formatted book of your journal entries")
                }

                Button {
                    exportMarkdown()
                } label: {
                    dataRow("doc.plaintext", "Export as Markdown (.md)", "Front-matter + Markdown for every entry")
                }

                Button {
                    exportPlainText()
                } label: {
                    dataRow("text.alignleft", "Export as Plain Text (.txt)", "Readable in any text editor")
                }
            }
            .listRowBackground(palette.surfaceContainer)

            Section("Import") {
                Picker("When importing backups", selection: $importMode) {
                    ForEach(ImportMode.allCases, id: \.self) { m in
                        Text(m.label).tag(m)
                    }
                }

                Button {
                    appState.lockManager.expectExternalScreen()
                    showingImporter = true
                } label: {
                    dataRow("square.and.arrow.down", "Import backup, JSON, Markdown, or Text", "Re-importing never duplicates entries in Merge mode")
                }
            }
            .listRowBackground(palette.surfaceContainer)
        }
        .scrollContentBackground(.hidden)
        .background(palette.background.ignoresSafeArea())
        .navigationTitle("Import & export")
        .sheet(item: $shareItem) { payload in
            ActivityShareSheet(items: payload.items)
        }
        .fileImporter(
            isPresented: $showingImporter,
            allowedContentTypes: [.zip, .json, .plainText, .data],
            allowsMultipleSelection: false
        ) { result in
            handleImport(result)
        }
        .alert("Encrypted backup", isPresented: Binding(
            get: { pendingEncryptedData != nil },
            set: { if !$0 { pendingEncryptedData = nil } }
        )) {
            SecureField("Passphrase", text: $decryptPassphrase)
            Button("Decrypt & Import") {
                if let data = pendingEncryptedData {
                    do {
                        let report = try appState.repository.importArchiveData(data, passphrase: decryptPassphrase, mode: importMode)
                        appState.refresh()
                        statusMessage = "Imported: \(report.summary)"
                    } catch {
                        statusMessage = "Import failed: \(error.localizedDescription)"
                    }
                }
                pendingEncryptedData = nil
                decryptPassphrase = ""
            }
            Button("Cancel", role: .cancel) {
                pendingEncryptedData = nil
                decryptPassphrase = ""
            }
        } message: {
            Text("Enter the passphrase used to encrypt this backup.")
        }
    }

    private func dataRow(_ icon: String, _ title: String, _ sub: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .foregroundStyle(palette.primary)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(palette.onSurface)
                Text(sub).font(.caption).foregroundStyle(palette.onSurfaceVariant)
            }
        }
        .padding(.vertical, 2)
    }

    private func exportFullZip(encrypted: Bool) {
        do {
            let pass = KeychainStore.get(.backupPassphrase)
            if encrypted && pass.isEmpty {
                statusMessage = "Set a backup passphrase in Backup settings first."
                return
            }
            let (name, data) = try backupService.buildBackupPayload(
                includeMedia: appState.backupSettings.includeMedia,
                encrypt: encrypted,
                passphrase: pass
            )
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
            try data.write(to: url, options: .atomic)
            appState.lockManager.expectExternalScreen()
            shareItem = SharePayload(items: [url])
        } catch {
            statusMessage = "Export failed: \(error.localizedDescription)"
        }
    }

    private func exportPDF() {
        let entries = appState.activeEntries
        guard !entries.isEmpty else {
            statusMessage = "No entries to export."
            return
        }
        if let url = backupService.renderPDF(entries: entries, title: "Journal-Export") {
            appState.lockManager.expectExternalScreen()
            shareItem = SharePayload(items: [url])
        } else {
            statusMessage = "Could not generate PDF."
        }
    }

    private func exportMarkdown() {
        let md = appState.repository.exportMarkdownBundle()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Journal-Export.md")
        do {
            try md.write(to: url, atomically: true, encoding: .utf8)
            appState.lockManager.expectExternalScreen()
            shareItem = SharePayload(items: [url])
        } catch {
            statusMessage = "Export failed: \(error.localizedDescription)"
        }
    }

    private func exportPlainText() {
        let txt = appState.repository.exportPlainTextBundle()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Journal-Export.txt")
        do {
            try txt.write(to: url, atomically: true, encoding: .utf8)
            appState.lockManager.expectExternalScreen()
            shareItem = SharePayload(items: [url])
        } catch {
            statusMessage = "Export failed: \(error.localizedDescription)"
        }
    }

    private func handleImport(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result, let url = urls.first else { return }
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }

        guard let data = try? Data(contentsOf: url) else {
            statusMessage = "Could not read file."
            return
        }

        if BackupCrypto.isEncrypted(data) {
            decryptPassphrase = KeychainStore.get(.backupPassphrase)
            pendingEncryptedData = data
            return
        }

        let ext = url.pathExtension.lowercased()
        if ext == "md" || ext == "txt" {
            if let text = String(data: data, encoding: .utf8) {
                let rep = appState.repository.importMarkdownOrText(fileName: url.lastPathComponent, content: text)
                appState.refresh()
                statusMessage = "Imported: \(rep.summary)"
            }
            return
        }

        do {
            let rep = try appState.repository.importArchiveData(data, passphrase: nil, mode: importMode)
            appState.refresh()
            statusMessage = "Imported: \(rep.summary)"
        } catch {
            statusMessage = "Import failed: \(error.localizedDescription)"
        }
    }
}
