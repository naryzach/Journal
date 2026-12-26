import SwiftUI
import UniformTypeIdentifiers
#if canImport(JournalKit)
import JournalKit
#endif

/// Where backups go and when, and how they come back.
public struct BackupView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var backupService: BackupService
    @Environment(\.journalPalette) private var palette

    @State private var address = ""
    @State private var user = ""
    @State private var password = ""
    @State private var folder = "Journal"
    @State private var passphrase = ""
    @State private var repeated = ""
    @State private var isChangingPassphrase = false

    @State private var notice: Notice?
    @State private var showingFolderPicker = false
    /// The certificate of a server that nobody vouches for, waiting for the user's decision.
    @State private var certificate: String?
    @State private var found: [BackupPlace: [BackupFile]] = [:]
    @State private var restoring: Found?
    @State private var deleting: Found?
    @State private var locked: LockedFile?

    private struct Found: Identifiable {
        let place: BackupPlace
        let file: BackupFile
        var id: String { place.rawValue + file.name }
    }

    private var settings: BackupSettings { appState.backupSettings }
    private var isBusy: Bool { backupService.job != nil }
    private var places: [BackupPlace] { JournalBackups.activePlaces(settings) }

    public init() {}

    public var body: some View {
        List {
            now
            server
            folderSection
            options
            encryption
            if !places.isEmpty { restore }
        }
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background(palette.background.ignoresSafeArea())
        .navigationTitle("Backup")
        .onAppear(perform: load)
        .fileImporter(isPresented: $showingFolderPicker, allowedContentTypes: [.folder]) { use(folder: $0) }
        .alert("Trust this server?", isPresented: isSet($certificate), presenting: certificate) { print in
            Button("Trust it") { connect(trusting: print) }
            Button("Cancel", role: .cancel) {}
        } message: { print in
            Text("Nobody vouches for its certificate, which is normal for a home server. Only go on if this is your server's fingerprint:\n\n\(print)")
        }
        .confirmationDialog(restoring.map { "Backup from \($0.file.label)" } ?? "", isPresented: isSet($restoring), titleVisibility: .visible, presenting: restoring) { item in
            Button("Add what is missing here") { bringBack(item, .merge) }
            Button("Replace everything", role: .destructive) { bringBack(item, .replace) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Adding keeps the newer version of each entry. Replacing first deletes everything that is in the journal on this phone.")
        }
        .confirmationDialog(deleting.map { "Delete the backup from \($0.file.label)?" } ?? "", isPresented: isSet($deleting), titleVisibility: .visible, presenting: deleting) { item in
            Button("Delete", role: .destructive) { delete(item) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("It can't be brought back.")
        }
        .passphrasePrompt($locked) { notice = $0 }
    }

    private func isSet<T>(_ value: Binding<T?>) -> Binding<Bool> {
        Binding(get: { value.wrappedValue != nil }, set: { if !$0 { value.wrappedValue = nil } })
    }

    private func setting<T>(_ path: WritableKeyPath<BackupSettings, T>) -> Binding<T> {
        Binding(get: { appState.backupSettings[keyPath: path] }, set: { value in appState.updateBackupSettings { $0[keyPath: path] = value } })
    }

    // MARK: - Sections

    private var now: some View {
        Section {
            Button {
                Keyboard.close()
                notice = nil
                Task {
                    notice = await backupService.backUpNow()
                    found = [:]
                }
            } label: {
                HStack(spacing: 8) {
                    if let job = backupService.job {
                        ProgressView()
                        Text(job)
                    } else {
                        Image(systemName: "icloud.and.arrow.up.fill")
                        Text("Back up now").fontWeight(.semibold)
                    }
                }
                .foregroundStyle(places.isEmpty ? palette.outline : palette.primary)
            }
            .disabled(isBusy || places.isEmpty)
            if let notice { NoticeText(notice) }
        } footer: {
            Text(places.isEmpty ? "Your journal is only on this phone. Set up a server or a folder below." : "The backup goes on for a while when you leave the app.")
        }
        .listRowBackground(palette.surfaceContainer)
    }

    private var server: some View {
        Section {
            if settings.webDav.isConfigured {
                Toggle("Back up to this server", isOn: setting(\.webDav.enabled))
                    .tint(palette.primary)
            }
            TextField(String("https://nas.example.com:5006"), text: $address)
                .accessibilityLabel("Server address")
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
            TextField("Username", text: $user)
                .accessibilityLabel("Username")
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            SecureField("Password", text: $password)
                .accessibilityLabel("Password")
            TextField("Folder on the server", text: $folder)
                .accessibilityLabel("Folder on the server")
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Test and save") { connect() }
                .fontWeight(.semibold)
                .disabled(address.trimmingCharacters(in: .whitespaces).isEmpty || isBusy)
            if !settings.webDav.trustedCertSha256.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Label("Certificate you trust", systemImage: "checkmark.shield.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(palette.good)
                        Spacer()
                        Button("Forget") { appState.updateBackupSettings { $0.webDav.trustedCertSha256 = "" } }
                            .buttonStyle(.borderless)
                            .font(.caption)
                            .foregroundStyle(palette.error)
                    }
                    Text(settings.webDav.trustedCertSha256)
                        .font(.caption2.monospaced())
                        .foregroundStyle(palette.onSurfaceVariant)
                }
            }
            last(settings.webDav.lastAt, settings.webDav.lastOk, settings.webDav.lastMessage)
        } header: {
            Text("Server")
        } footer: {
            Text("Synology, QNAP, TrueNAS, Nextcloud, ownCloud: anything that speaks WebDAV over https.")
        }
        .listRowBackground(palette.surfaceContainer)
    }

    private var folderSection: some View {
        Section {
            if settings.folder.isConfigured {
                Toggle("Back up to this folder", isOn: setting(\.folder.enabled))
                    .tint(palette.primary)
            }
            Button { showingFolderPicker = true } label: {
                HStack {
                    Text(settings.folder.isConfigured ? settings.folder.label : "Choose a folder…")
                        .foregroundStyle(palette.onSurface)
                    Spacer()
                    Image(systemName: "folder").foregroundStyle(palette.primary)
                }
            }
            last(settings.folder.lastAt, settings.folder.lastOk, settings.folder.lastMessage)
        } header: {
            Text("Folder")
        } footer: {
            Text("In iCloud Drive, on this iPhone, or of any app that shows up in Files.")
        }
        .listRowBackground(palette.surfaceContainer)
    }

    @ViewBuilder private func last(_ at: Int64, _ isOk: Bool, _ message: String) -> some View {
        if at > 0 {
            Text("\(isOk ? "Last backup" : "Failed on") \(JournalFmt.dateTime(at)). \(message)")
                .font(.caption)
                .foregroundStyle(isOk ? palette.onSurfaceVariant : palette.error)
        }
    }

    private var options: some View {
        Section {
            Picker("Automatically", selection: setting(\.auto)) {
                ForEach(AutoBackup.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            if settings.auto != .off {
                Toggle("To the server only on Wi-Fi", isOn: setting(\.wifiOnly))
                    .tint(palette.primary)
            }
            Toggle("With photos and voice notes", isOn: setting(\.includeMedia))
                .tint(palette.primary)
            Stepper("Keep the latest \(settings.keepLast)", value: setting(\.keepLast), in: 1...50)
        } header: {
            Text("When and what")
        } footer: {
            if settings.auto != .off {
                Text("iOS doesn't let an app start by itself at a set time. Journal makes the backup when you open or leave it.")
            }
        }
        .listRowBackground(palette.surfaceContainer)
    }

    private var encryption: some View {
        Section {
            Toggle("Encrypt the backups", isOn: Binding(get: { settings.encrypt || isChangingPassphrase }, set: { isOn in
                passphrase = ""
                repeated = ""
                // It is on once there is a passphrase.
                isChangingPassphrase = isOn && !hasPassphrase
                appState.updateBackupSettings { $0.encrypt = isOn && hasPassphrase }
            }))
            .tint(palette.primary)
            if isChangingPassphrase {
                SecureField("Passphrase", text: $passphrase)
                    .accessibilityLabel("Passphrase")
                    .textContentType(.newPassword)
                SecureField("The same again", text: $repeated)
                    .accessibilityLabel("The same again")
                    .textContentType(.newPassword)
                Button("Save the passphrase", action: savePassphrase)
                    .fontWeight(.semibold)
                    .disabled(passphrase.isEmpty || passphrase != repeated)
            } else if settings.encrypt {
                Button("Change the passphrase") { isChangingPassphrase = true }
            }
        } header: {
            Text("Encryption")
        } footer: {
            Text("Without the passphrase nobody can open the backups, and neither can you. Keep it somewhere outside this phone. Journal for Android opens them, too.")
        }
        .listRowBackground(palette.surfaceContainer)
    }

    private var hasPassphrase: Bool { !KeychainStore.get(.backupPassphrase).isEmpty }

    private func savePassphrase() {
        Keyboard.close()
        guard KeychainStore.set(passphrase, for: .backupPassphrase) else {
            notice = Notice(text: "The passphrase could not be stored in the keychain.", isError: true)
            return
        }
        appState.updateBackupSettings {
            $0.encrypt = true
            // The next backup is a new one, even if nothing was written.
            $0.webDav.lastFingerprint = ""
            $0.folder.lastFingerprint = ""
        }
        isChangingPassphrase = false
        passphrase = ""
        repeated = ""
    }

    private var restore: some View {
        Section {
            ForEach(places) { place in
                if let files = found[place] {
                    if files.isEmpty {
                        Text("\(place.label): no backups yet")
                            .foregroundStyle(palette.onSurfaceVariant)
                    }
                    ForEach(files) { file in
                        Button { restoring = Found(place: place, file: file) } label: { row(place, file) }
                            .swipeActions {
                                Button { deleting = Found(place: place, file: file) } label: { Label("Delete", systemImage: "trash") }
                                    .tint(palette.error)
                            }
                    }
                }
            }
            if found.isEmpty {
                Button { look() } label: { Label("Show the backups", systemImage: "clock.arrow.circlepath") }
            }
        } header: {
            Text("Bring a backup back")
        }
        .listRowBackground(palette.surfaceContainer)
        .disabled(isBusy)
    }

    private func row(_ place: BackupPlace, _ file: BackupFile) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(file.label)
                        .foregroundStyle(palette.onSurface)
                    if BackupNames.isEncrypted(file.name) {
                        Image(systemName: "lock.fill")
                            .font(.caption2)
                            .foregroundStyle(palette.primary)
                            .accessibilityLabel("Encrypted")
                    }
                }
                Text(place.label)
                    .font(.caption)
                    .foregroundStyle(palette.onSurfaceVariant)
            }
            Spacer()
            Text(JournalFmt.fileSize(file.sizeBytes))
                .font(.caption)
                .foregroundStyle(palette.onSurfaceVariant)
        }
        .contentShape(Rectangle())
    }

    // MARK: - Setting up

    private func load() {
        // Coming back to this page must not undo what is being typed.
        guard address.isEmpty else { return }
        address = settings.webDav.url
        user = settings.webDav.user
        password = KeychainStore.get(.webDavPassword)
        folder = settings.webDav.folder.isEmpty ? "Journal" : settings.webDav.folder
    }

    private func connect(trusting: String? = nil) {
        Keyboard.close()
        notice = nil
        var settings = appState.backupSettings
        let url = address.trimmingCharacters(in: .whitespacesAndNewlines)
        // A certificate that was accepted for one server says nothing about another one.
        settings.webDav.trustedCertSha256 = trusting ?? (url == settings.webDav.url ? settings.webDav.trustedCertSha256 : "")
        settings.webDav.enabled = true
        settings.webDav.url = url
        settings.webDav.user = user.trimmingCharacters(in: .whitespacesAndNewlines)
        settings.webDav.folder = folder.trimmingCharacters(in: .whitespacesAndNewlines)
        settings.webDav.lastFingerprint = ""
        let password = password
        Task {
            do {
                let label = try await backupService.run("Trying the server…") { [backups = backupService.backups, settings] in
                    let place = try backups.destination(.server, settings: settings, password: password)
                    try await place.check()
                    return place.label
                }
                guard KeychainStore.set(password, for: .webDavPassword) else {
                    notice = Notice(text: "The connection works, but the password could not be stored in the keychain.", isError: true)
                    return
                }
                appState.updateBackupSettings { [settings] in $0.webDav = settings.webDav }
                found = [:]
                notice = Notice(text: "Connected. Backups go to \(label).")
            } catch BackupError.certificate(let reason) {
                do {
                    certificate = try await PinnedTls.fetchFingerprint(of: WebDavDestination.parse(url))
                } catch {
                    notice = Notice(text: reason, isError: true)
                }
            } catch {
                notice = Notice(text: JournalBackups.reason(error), isError: true)
            }
        }
    }

    private func use(folder result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let bookmark = try FolderDestination.bookmark(for: url)
            appState.updateBackupSettings {
                $0.folder.enabled = true
                $0.folder.bookmark = bookmark
                $0.folder.path = ""
                $0.folder.label = url.lastPathComponent
                $0.folder.lastFingerprint = ""
            }
            found = [:]
            notice = Notice(text: "Backups go to \(url.lastPathComponent).")
        } catch {
            notice = Notice(text: "That folder can't be used. \(error.localizedDescription)", isError: true)
        }
    }

    // MARK: - Bringing one back

    private func look() {
        notice = nil
        Task {
            do {
                let places = places
                let (files, problems) = try await backupService.run("Looking for backups…") { [backups = backupService.backups] () async throws -> ([BackupPlace: [BackupFile]], [String]) in
                    var files: [BackupPlace: [BackupFile]] = [:]
                    var problems: [String] = []
                    for place in places {
                        do { files[place] = try await backups.list(place) } catch { problems.append("\(place.label): \(JournalBackups.reason(error))") }
                    }
                    return (files, problems)
                }
                found = files
                if !problems.isEmpty { notice = Notice(text: problems.joined(separator: " "), isError: true) }
            } catch {
                notice = Notice(text: JournalBackups.reason(error), isError: true)
            }
        }
    }

    private func bringBack(_ item: Found, _ mode: ImportMode) {
        notice = nil
        Task {
            do {
                let file = try await backupService.run("Fetching the backup…") { [backups = backupService.backups] in
                    try await backups.download(item.file, from: item.place)
                }
                if let result = await backupService.takeOver(file, mode: mode) { notice = result } else { locked = LockedFile(url: file, mode: mode) }
            } catch {
                notice = Notice(text: "Nothing was changed. \(JournalBackups.reason(error))", isError: true)
            }
        }
    }

    private func delete(_ item: Found) {
        Task {
            do {
                try await backupService.run("Deleting…") { [backups = backupService.backups] in
                    try await backups.delete(item.file, from: item.place)
                }
                found[item.place]?.removeAll { $0.name == item.file.name }
            } catch {
                notice = Notice(text: JournalBackups.reason(error), isError: true)
            }
        }
    }
}

// MARK: - Shared with the import page

struct NoticeText: View {
    @Environment(\.journalPalette) private var palette
    let notice: Notice

    init(_ notice: Notice) { self.notice = notice }

    var body: some View {
        Text(notice.text)
            .font(.subheadline)
            .foregroundStyle(notice.isError ? palette.error : palette.good)
    }
}

enum Keyboard {
    @MainActor static func close() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}

extension View {
    /// Asks for the passphrase of an encrypted backup until it fits.
    func passphrasePrompt(_ locked: Binding<LockedFile?>, onDone: @escaping (Notice) -> Void) -> some View {
        modifier(PassphrasePrompt(locked: locked, onDone: onDone))
    }
}

private struct PassphrasePrompt: ViewModifier {
    @EnvironmentObject var backupService: BackupService
    @Binding var locked: LockedFile?
    let onDone: (Notice) -> Void
    @State private var passphrase = ""

    func body(content: Content) -> some View {
        content.alert(
            locked?.wasWrong == true ? "That passphrase doesn't fit" : "This backup is encrypted",
            isPresented: Binding(get: { locked != nil }, set: { if !$0 { locked = nil } }),
            presenting: locked
        ) { file in
            SecureField("Passphrase", text: $passphrase)
            Button("Open") { open(file) }
            Button("Cancel", role: .cancel) {
                passphrase = ""
                try? FileManager.default.removeItem(at: file.url)
            }
        } message: { _ in
            Text("Enter the passphrase it was made with.")
        }
    }

    private func open(_ file: LockedFile) {
        let typed = passphrase
        passphrase = ""
        Task {
            if let notice = await backupService.takeOver(file.url, mode: file.mode, passphrase: typed) {
                onDone(notice)
            } else {
                // The question that was just answered has to be gone before it can be asked again.
                try? await Task.sleep(nanoseconds: 400_000_000)
                locked = LockedFile(url: file.url, mode: file.mode, wasWrong: true)
            }
        }
    }
}
