import SwiftUI
import UniformTypeIdentifiers
#if canImport(JournalKit)
import JournalKit
#endif

/// Full Backup Screen matching Android `BackupScreen.kt`:
/// - WebDAV NAS configuration (URL, username, Keychain password, folder)
/// - Self-signed TLS certificate inspection & exact SHA-256 pinning (commit c2dda49) + Forget option
/// - AES-256-GCM passphrase encryption (`JRNLENC1`, Keychain stored)
/// - Local / iCloud folder backup destination
/// - Manual "Back up now" with background task completion (commit 16c99d2)
/// - Remote backup listing, pruning, and Merge/Replace restore
public struct BackupView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var backupService: BackupService
    @Environment(\.journalPalette) private var palette

    @State private var webDavEnabled: Bool = false
    @State private var webDavUrl: String = ""
    @State private var webDavUser: String = ""
    @State private var webDavPassword: String = ""
    @State private var webDavFolder: String = "Journal"
    @State private var trustedSha: String = ""

    @State private var folderEnabled: Bool = false
    @State private var encryptBackups: Bool = false
    @State private var passphrase: String = ""
    @State private var includeMedia: Bool = true
    @State private var keepLast: Int = 7
    @State private var autoMode: AutoBackup = .off

    @State private var showingFolderPicker = false
    @State private var restoringBackup: RemoteBackup? = nil
    @State private var restoreMode: ImportMode = .merge
    @State private var restorePassphrase: String = ""
    @State private var restoreStatus: String? = nil

    public init() {}

    public var body: some View {
        List {
            // Manual Backup Now
            Section {
                Button {
                    saveConfig()
                    backupService.runManualBackup()
                } label: {
                    HStack {
                        if backupService.isRunning {
                            ProgressView().padding(.trailing, 6)
                            Text(backupService.progressMessage.isEmpty ? "Working…" : backupService.progressMessage)
                        } else {
                            Image(systemName: "icloud.and.arrow.up.fill")
                            Text("Back up now")
                                .fontWeight(.semibold)
                        }
                        Spacer()
                    }
                    .foregroundStyle(palette.primary)
                }
                .disabled(backupService.isRunning || (!webDavEnabled && !folderEnabled))

                if let notice = backupService.lastNotice {
                    Text(notice)
                        .font(.caption)
                        .foregroundStyle(palette.good)
                }
                if let err = backupService.lastError {
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(palette.error)
                }
            } header: {
                Text("Backup")
            } footer: {
                Text("A manual backup continues in the background if you switch apps and notifies you when done.")
            }
            .listRowBackground(palette.surfaceContainer)

            // WebDAV NAS
            Section {
                Toggle("Enable NAS (WebDAV)", isOn: $webDavEnabled)
                    .tint(palette.primary)
                    .onChange(of: webDavEnabled) { _ in saveConfig() }

                TextField("Server URL (e.g. https://nas.local:5006)", text: $webDavUrl)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                TextField("Username", text: $webDavUser)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField("Password (stored in Keychain)", text: $webDavPassword)
                TextField("Remote folder", text: $webDavFolder)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                HStack {
                    Button("Save & Test connection") {
                        saveConfig()
                        Task {
                            await backupService.testWebDav(
                                url: webDavUrl,
                                user: webDavUser,
                                password: webDavPassword,
                                folder: webDavFolder,
                                trustedSha: trustedSha
                            )
                        }
                    }
                    .disabled(webDavUrl.trimmingCharacters(in: .whitespaces).isEmpty || backupService.isRunning)

                    Spacer()

                    Button("Inspect cert") {
                        saveConfig()
                        Task { await backupService.inspectCertificate(url: webDavUrl) }
                    }
                    .font(.caption)
                    .foregroundStyle(palette.onSurfaceVariant)
                    .disabled(webDavUrl.trimmingCharacters(in: .whitespaces).isEmpty || backupService.isRunning)
                }

                // Pinned self-signed certificate status
                if !trustedSha.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Label("Pinned TLS certificate", systemImage: "checkmark.shield.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(palette.good)
                            Spacer()
                            Button("Forget") {
                                trustedSha = ""
                                saveConfig()
                            }
                            .font(.caption)
                            .foregroundStyle(palette.error)
                        }
                        Text(trustedSha)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(palette.onSurfaceVariant)
                    }
                }

                if appState.backupSettings.webDav.lastAt > 0 {
                    let ok = appState.backupSettings.webDav.lastOk
                    Text("\(ok ? "Last backup" : "Last error"): \(JournalFmt.dateTime(appState.backupSettings.webDav.lastAt)) — \(appState.backupSettings.webDav.lastMessage)")
                        .font(.caption)
                        .foregroundStyle(ok ? palette.onSurfaceVariant : palette.error)
                }
            } header: {
                Text("NAS / WebDAV")
            } footer: {
                Text("Works with Synology, QNAP, TrueNAS, Nextcloud, ownCloud, and any WebDAV server. Self-signed certificates are pinned by exact SHA-256 fingerprint.")
            }
            .listRowBackground(palette.surfaceContainer)

            // Local / iCloud Folder
            Section("Local or iCloud Drive folder") {
                Toggle("Enable folder backup", isOn: $folderEnabled)
                    .tint(palette.primary)
                    .onChange(of: folderEnabled) { _ in saveConfig() }

                Button {
                    appState.lockManager.expectExternalScreen()
                    showingFolderPicker = true
                } label: {
                    HStack {
                        Text(appState.backupSettings.folder.isConfigured ? appState.backupSettings.folder.label : "Choose backup folder…")
                            .foregroundStyle(palette.onSurface)
                        Spacer()
                        Image(systemName: "folder")
                            .foregroundStyle(palette.primary)
                    }
                }

                if appState.backupSettings.folder.lastAt > 0 {
                    Text("Last saved: \(JournalFmt.dateTime(appState.backupSettings.folder.lastAt)) — \(appState.backupSettings.folder.lastMessage)")
                        .font(.caption)
                        .foregroundStyle(palette.onSurfaceVariant)
                }
            }
            .listRowBackground(palette.surfaceContainer)

            // Options & Encryption
            Section {
                Toggle("Encrypt backups (AES-256-GCM)", isOn: $encryptBackups)
                    .tint(palette.primary)
                    .onChange(of: encryptBackups) { _ in saveConfig() }

                if encryptBackups {
                    SecureField("Backup passphrase (required)", text: $passphrase)
                        .onChange(of: passphrase) { newVal in
                            KeychainStore.set(newVal, for: .backupPassphrase)
                        }
                }

                Toggle("Include photos & voice notes", isOn: $includeMedia)
                    .tint(palette.primary)
                    .onChange(of: includeMedia) { _ in saveConfig() }

                Stepper("Keep newest \(keepLast) backups", value: $keepLast, in: 1...50)
                    .onChange(of: keepLast) { _ in saveConfig() }

                Picker("Automatic reminder", selection: $autoMode) {
                    ForEach(AutoBackup.allCases, id: \.self) { m in
                        Text(m.label).tag(m)
                    }
                }
                .onChange(of: autoMode) { _ in saveConfig() }
            } header: {
                Text("Options & Encryption")
            } footer: {
                Text("Encrypted backups use PBKDF2-HMAC-SHA256 + AES-256-GCM (JRNLENC1 format), compatible with Journal for Android. Don't lose your passphrase.")
            }
            .listRowBackground(palette.surfaceContainer)

            // Remote backups list & restore
            if webDavEnabled && !webDavUrl.isEmpty {
                Section("Remote backups on NAS") {
                    Button {
                        saveConfig()
                        Task { await backupService.refreshRemoteBackups() }
                    } label: {
                        Label("Refresh remote backups", systemImage: "arrow.clockwise")
                    }

                    if let rs = restoreStatus {
                        Text(rs)
                            .font(.caption)
                            .foregroundStyle(palette.primary)
                    }

                    ForEach(backupService.remoteBackups) { item in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(BackupNames.label(for: item.name))
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(palette.onSurface)
                                    if item.isEncrypted {
                                        Image(systemName: "lock.fill")
                                            .font(.caption2)
                                            .foregroundStyle(palette.primary)
                                    }
                                }
                                Text("\(item.name) • \(JournalFmt.fileSize(item.sizeBytes))")
                                    .font(.caption2)
                                    .foregroundStyle(palette.onSurfaceVariant)
                            }
                            Spacer()
                            Button("Restore") {
                                restorePassphrase = KeychainStore.get(.backupPassphrase)
                                restoringBackup = item
                            }
                            .font(.caption.weight(.semibold))
                        }
                        .swipeActions {
                            Button(role: .destructive) {
                                Task { await backupService.deleteRemoteBackup(item) }
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                }
                .listRowBackground(palette.surfaceContainer)
            }
        }
        .scrollContentBackground(.hidden)
        .background(palette.background.ignoresSafeArea())
        .navigationTitle("Backup")
        .onAppear { loadFromSettings() }
        .onDisappear { saveConfig() }
        .fileImporter(isPresented: $showingFolderPicker, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result {
                _ = url.startAccessingSecurityScopedResource()
                appState.updateBackupSettings { b in
                    b.folder.path = url.path
                    b.folder.label = url.lastPathComponent
                    b.folder.enabled = true
                }
                folderEnabled = true
            }
        }
        .alert("Trust self-signed certificate?", isPresented: Binding(
            get: { backupService.pendingCertFingerprint != nil },
            set: { if !$0 { backupService.pendingCertFingerprint = nil } }
        )) {
            Button("Trust this certificate") {
                if let fp = backupService.pendingCertFingerprint {
                    trustedSha = fp
                    backupService.pendingCertFingerprint = nil
                    saveConfig()
                    Task {
                        await backupService.testWebDav(
                            url: webDavUrl,
                            user: webDavUser,
                            password: webDavPassword,
                            folder: webDavFolder,
                            trustedSha: fp
                        )
                    }
                }
            }
            Button("Cancel", role: .cancel) {
                backupService.pendingCertFingerprint = nil
            }
        } message: {
            Text("The server presented a certificate with SHA-256 fingerprint:\n\n\(backupService.pendingCertFingerprint ?? "")\n\nOnly trust this if it matches your NAS certificate.")
        }
        .sheet(item: $restoringBackup) { backup in
            NavigationStack {
                Form {
                    Section("Backup") {
                        Text(BackupNames.label(for: backup.name))
                        Text(JournalFmt.fileSize(backup.sizeBytes))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Section("Restore mode") {
                        Picker("Mode", selection: $restoreMode) {
                            ForEach(ImportMode.allCases, id: \.self) { m in
                                Text(m.label).tag(m)
                            }
                        }
                        .pickerStyle(.inline)
                    }
                    if backup.isEncrypted {
                        Section("Passphrase") {
                            SecureField("Enter backup passphrase", text: $restorePassphrase)
                        }
                    }
                }
                .navigationTitle("Restore backup")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button("Cancel") { restoringBackup = nil }
                    }
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("Restore") {
                            let target = backup
                            restoringBackup = nil
                            Task {
                                do {
                                    let rep = try await backupService.restoreRemoteBackup(
                                        target,
                                        passphrase: target.isEncrypted ? restorePassphrase : nil,
                                        mode: restoreMode
                                    )
                                    appState.refresh()
                                    restoreStatus = "Restored: \(rep.summary)"
                                } catch {
                                    restoreStatus = "Restore failed: \(error.localizedDescription)"
                                }
                            }
                        }
                        .fontWeight(.semibold)
                    }
                }
            }
            .presentationDetents([.medium])
        }
    }

    private func loadFromSettings() {
        let b = appState.backupSettings
        webDavEnabled = b.webDav.enabled
        webDavUrl = b.webDav.url
        webDavUser = b.webDav.user
        webDavPassword = KeychainStore.get(.webDavPassword)
        webDavFolder = b.webDav.folder.isEmpty ? "Journal" : b.webDav.folder
        trustedSha = b.webDav.trustedCertSha256
        folderEnabled = b.folder.enabled
        encryptBackups = b.encrypt
        passphrase = KeychainStore.get(.backupPassphrase)
        includeMedia = b.includeMedia
        keepLast = b.keepLast
        autoMode = b.auto
    }

    private func saveConfig() {
        KeychainStore.set(webDavPassword, for: .webDavPassword)
        KeychainStore.set(passphrase, for: .backupPassphrase)
        appState.updateBackupSettings { b in
            b.webDav.enabled = webDavEnabled
            b.webDav.url = webDavUrl.trimmingCharacters(in: .whitespacesAndNewlines)
            b.webDav.user = webDavUser.trimmingCharacters(in: .whitespacesAndNewlines)
            b.webDav.folder = webDavFolder.trimmingCharacters(in: .whitespacesAndNewlines)
            b.webDav.trustedCertSha256 = trustedSha
            b.folder.enabled = folderEnabled
            b.encrypt = encryptBackups
            b.includeMedia = includeMedia
            b.keepLast = keepLast
            b.auto = autoMode
        }
    }
}
