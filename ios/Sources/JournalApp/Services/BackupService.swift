import Foundation
import UIKit
#if canImport(JournalKit)
import JournalKit
#endif

/// Coordinates ZIP backups, optional AES-256-GCM passphrase encryption, WebDAV NAS sync with
/// self-signed TLS pinning, local/iCloud folder backups, PDF rendering, and background task completion
/// (port of Android commit 16c99d2: a manually started backup finishes cleanly after leaving the screen).
@MainActor
public final class BackupService: ObservableObject {
    @Published public var isRunning: Bool = false
    @Published public var progressMessage: String = ""
    @Published public var lastNotice: String? = nil
    @Published public var lastError: String? = nil
    @Published public var remoteBackups: [RemoteBackup] = []
    @Published public var pendingCertFingerprint: String? = nil

    private let repository: JournalRepository

    public init(repository: JournalRepository) {
        self.repository = repository
    }

    // MARK: - Build Archive Bytes

    public func buildBackupPayload(includeMedia: Bool, encrypt: Bool, passphrase: String) throws -> (fileName: String, data: Data) {
        let zipData = try repository.exportZipArchive(includeMedia: includeMedia)
        let finalData: Data
        if encrypt {
            guard !passphrase.isEmpty else { throw BackupCryptoError.emptyPassphrase }
            finalData = try BackupCrypto.encrypt(zipData, passphrase: passphrase)
        } else {
            finalData = zipData
        }
        let name = BackupNames.forDate(Date(), encrypted: encrypt)
        return (name, finalData)
    }

    // MARK: - Manual Backup with Background Task Completion (commit 16c99d2)

    public func runManualBackup() {
        guard !isRunning else { return }
        isRunning = true
        lastError = nil
        lastNotice = nil
        progressMessage = "Preparing backup…"

        let settings = repository.backupSettings
        let webDavPassword = KeychainStore.get(.webDavPassword)
        let passphrase = KeychainStore.get(.backupPassphrase)

        // Request background execution time so leaving the app/screen doesn't abort an in-progress backup
        var bgTaskId: UIBackgroundTaskIdentifier = .invalid
        bgTaskId = UIApplication.shared.beginBackgroundTask(withName: "JournalManualBackup") {
            ReminderManager.postBackupNotification(
                title: "Journal backup paused",
                body: "iOS suspended the backup before it could finish. Reopen Journal to retry."
            )
            if bgTaskId != .invalid {
                UIApplication.shared.endBackgroundTask(bgTaskId)
                bgTaskId = .invalid
            }
        }

        Task {
            defer {
                self.isRunning = false
                self.progressMessage = ""
                if bgTaskId != .invalid {
                    UIApplication.shared.endBackgroundTask(bgTaskId)
                    bgTaskId = .invalid
                }
            }

            do {
                let (fileName, payload) = try self.buildBackupPayload(
                    includeMedia: settings.includeMedia,
                    encrypt: settings.encrypt,
                    passphrase: passphrase
                )

                var destinationsRun: [String] = []

                if settings.webDav.isActive {
                    self.progressMessage = "Uploading to NAS…"
                    let client = try WebDavClient(
                        baseUrl: settings.webDav.url,
                        user: settings.webDav.user,
                        password: webDavPassword,
                        folder: settings.webDav.folder,
                        trustedCertSha256: settings.webDav.trustedCertSha256
                    )
                    try await client.upload(name: fileName, data: payload)
                    try? await client.removeUnfinished()

                    // Prune old remote copies keeping newest N
                    if settings.keepLast > 0 {
                        let list = try await client.list()
                        if list.count > settings.keepLast {
                            for old in list.dropFirst(settings.keepLast) {
                                try? await client.delete(old)
                            }
                        }
                        self.remoteBackups = Array(list.prefix(settings.keepLast))
                    }

                    let now = Int64(Date().timeIntervalSince1970 * 1000)
                    self.repository.updateBackupSettings { b in
                        b.webDav.lastAt = now
                        b.webDav.lastOk = true
                        b.webDav.lastMessage = "Backed up \(JournalFmt.fileSize(Int64(payload.count)))"
                    }
                    destinationsRun.append("NAS")
                }

                if settings.folder.isActive {
                    self.progressMessage = "Writing to folder…"
                    let folderURL = URL(fileURLWithPath: settings.folder.path, isDirectory: true)
                    let accessing = folderURL.startAccessingSecurityScopedResource()
                    defer { if accessing { folderURL.stopAccessingSecurityScopedResource() } }
                    try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
                    let target = folderURL.appendingPathComponent(fileName)
                    try payload.write(to: target, options: .atomic)

                    // Prune older backups in folder
                    if settings.keepLast > 0,
                       let contents = try? FileManager.default.contentsOfDirectory(at: folderURL, includingPropertiesForKeys: nil) {
                        let backups = contents.filter { BackupNames.isBackup($0.lastPathComponent) }
                            .sorted { $0.lastPathComponent > $1.lastPathComponent }
                        if backups.count > settings.keepLast {
                            for old in backups.dropFirst(settings.keepLast) {
                                try? FileManager.default.removeItem(at: old)
                            }
                        }
                    }

                    let now = Int64(Date().timeIntervalSince1970 * 1000)
                    self.repository.updateBackupSettings { b in
                        b.folder.lastAt = now
                        b.folder.lastOk = true
                        b.folder.lastMessage = "Saved \(JournalFmt.fileSize(Int64(payload.count)))"
                    }
                    destinationsRun.append("Folder")
                }

                let msg = destinationsRun.isEmpty
                    ? "Enable WebDAV or Folder backup first."
                    : "Backup finished (\(destinationsRun.joined(separator: " & ")), \(JournalFmt.fileSize(Int64(payload.count))))."
                self.lastNotice = msg

                if !destinationsRun.isEmpty && UIApplication.shared.applicationState != .active {
                    ReminderManager.postBackupNotification(title: "Journal backup finished", body: msg)
                }
            } catch let davErr as WebDavError {
                self.handleBackupFailure(davErr)
            } catch {
                self.lastError = error.localizedDescription
                if UIApplication.shared.applicationState != .active {
                    ReminderManager.postBackupNotification(title: "Journal backup failed", body: error.localizedDescription)
                }
            }
        }
    }

    private func handleBackupFailure(_ err: WebDavError) {
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        repository.updateBackupSettings { b in
            b.webDav.lastAt = now
            b.webDav.lastOk = false
            b.webDav.lastMessage = err.localizedDescription
        }
        lastError = err.localizedDescription
        if UIApplication.shared.applicationState != .active {
            ReminderManager.postBackupNotification(title: "Journal backup failed", body: err.localizedDescription)
        }
    }

    // MARK: - WebDAV Operations (Test, Inspect Self-Signed Cert, List, Restore)

    public func testWebDav(url: String, user: String, password: String, folder: String, trustedSha: String) async {
        isRunning = true
        lastError = nil
        lastNotice = nil
        pendingCertFingerprint = nil
        defer { isRunning = false }

        do {
            let client = try WebDavClient(baseUrl: url, user: user, password: password, folder: folder, trustedCertSha256: trustedSha)
            let detail = try await client.test()
            lastNotice = detail
        } catch let davErr as WebDavError where davErr.isCertificateError {
            lastError = davErr.localizedDescription
            // Inspect server's leaf certificate without trusting anything
            if let fp = try? await PinnedTls.fetchFingerprint(url: url) {
                pendingCertFingerprint = fp
            }
        } catch {
            lastError = error.localizedDescription
        }
    }

    public func inspectCertificate(url: String) async {
        isRunning = true
        lastError = nil
        pendingCertFingerprint = nil
        defer { isRunning = false }

        do {
            let fp = try await PinnedTls.fetchFingerprint(url: url)
            pendingCertFingerprint = fp
        } catch {
            lastError = error.localizedDescription
        }
    }

    public func refreshRemoteBackups() async {
        let b = repository.backupSettings.webDav
        guard b.isConfigured else { return }
        isRunning = true
        lastError = nil
        defer { isRunning = false }

        do {
            let client = try WebDavClient(
                baseUrl: b.url,
                user: b.user,
                password: KeychainStore.get(.webDavPassword),
                folder: b.folder,
                trustedCertSha256: b.trustedCertSha256
            )
            remoteBackups = try await client.list()
        } catch {
            lastError = error.localizedDescription
        }
    }

    public func restoreRemoteBackup(_ backup: RemoteBackup, passphrase: String?, mode: ImportMode) async throws -> ImportReport {
        let b = repository.backupSettings.webDav
        let client = try WebDavClient(
            baseUrl: b.url,
            user: b.user,
            password: KeychainStore.get(.webDavPassword),
            folder: b.folder,
            trustedCertSha256: b.trustedCertSha256
        )
        let data = try await client.download(backup)
        return try repository.importArchiveData(data, passphrase: passphrase, mode: mode)
    }

    public func deleteRemoteBackup(_ backup: RemoteBackup) async {
        let b = repository.backupSettings.webDav
        do {
            let client = try WebDavClient(
                baseUrl: b.url,
                user: b.user,
                password: KeychainStore.get(.webDavPassword),
                folder: b.folder,
                trustedCertSha256: b.trustedCertSha256
            )
            try await client.delete(backup)
            remoteBackups.removeAll { $0.id == backup.id }
        } catch {
            lastError = error.localizedDescription
        }
    }

    // MARK: - PDF Generation

    public func renderPDF(entries: [JournalEntry], title: String) -> URL? {
        let pageRect = CGRect(x: 0, y: 0, width: 612, height: 792) // US Letter
        let margin: CGFloat = 48
        let contentWidth = pageRect.width - 2 * margin
        let renderer = UIGraphicsPDFRenderer(bounds: pageRect)

        let titleFont = UIFont(descriptor: UIFont.boldSystemFont(ofSize: 20).fontDescriptor.withDesign(.serif) ?? UIFont.boldSystemFont(ofSize: 20).fontDescriptor, size: 20)
        let metaFont = UIFont.systemFont(ofSize: 11, weight: .medium)
        let bodyFont = UIFont(descriptor: UIFont.systemFont(ofSize: 12.5).fontDescriptor.withDesign(.serif) ?? UIFont.systemFont(ofSize: 12.5).fontDescriptor, size: 12.5)
        let ink = UIColor(red: 0.12, green: 0.14, blue: 0.13, alpha: 1.0)
        let forest = UIColor(red: 0.18, green: 0.36, blue: 0.31, alpha: 1.0)
        let muted = UIColor(red: 0.33, green: 0.35, blue: 0.31, alpha: 1.0)

        let pdfData = renderer.pdfData { ctx in
            var y: CGFloat = margin
            func startPage() {
                ctx.beginPage()
                y = margin
            }
            func ensureSpace(_ h: CGFloat) {
                if y + h > pageRect.height - margin {
                    startPage()
                }
            }

            startPage()
            for (index, entry) in entries.enumerated() {
                if index > 0 {
                    ensureSpace(32)
                    let linePath = UIBezierPath()
                    linePath.move(to: CGPoint(x: margin, y: y + 8))
                    linePath.addLine(to: CGPoint(x: pageRect.width - margin, y: y + 8))
                    UIColor.lightGray.withAlphaComponent(0.5).setStroke()
                    linePath.lineWidth = 0.75
                    linePath.stroke()
                    y += 22
                }

                let dateLine = JournalFmt.fullDate(epochDay: entry.dayEpoch) + "  ·  " + JournalFmt.time(entry.createdAt, zoneId: entry.zoneId)
                let dateAttr = NSAttributedString(string: dateLine, attributes: [.font: metaFont, .foregroundColor: forest])
                ensureSpace(18)
                dateAttr.draw(in: CGRect(x: margin, y: y, width: contentWidth, height: 18))
                y += 18

                if !entry.title.isEmpty {
                    let tAttr = NSAttributedString(string: entry.title, attributes: [.font: titleFont, .foregroundColor: ink])
                    let tRect = tAttr.boundingRect(with: CGSize(width: contentWidth, height: 400), options: [.usesLineFragmentOrigin], context: nil)
                    ensureSpace(tRect.height + 8)
                    tAttr.draw(in: CGRect(x: margin, y: y, width: contentWidth, height: ceil(tRect.height)))
                    y += ceil(tRect.height) + 6
                }

                var metaBits: [String] = []
                if entry.mood != .none { metaBits.append("Mood: \(entry.mood.label)") }
                if !entry.placeName.isEmpty { metaBits.append(entry.placeName) }
                if !entry.weather.isEmpty { metaBits.append(entry.weather) }
                if !entry.people.isEmpty { metaBits.append("With: \(entry.people.joined(separator: ", "))") }
                if !entry.tags.isEmpty { metaBits.append(entry.tags.map { "#\($0)" }.joined(separator: " ")) }
                if !metaBits.isEmpty {
                    let mAttr = NSAttributedString(string: metaBits.joined(separator: "  ·  "), attributes: [.font: metaFont, .foregroundColor: muted])
                    let mRect = mAttr.boundingRect(with: CGSize(width: contentWidth, height: 100), options: [.usesLineFragmentOrigin], context: nil)
                    ensureSpace(mRect.height + 8)
                    mAttr.draw(in: CGRect(x: margin, y: y, width: contentWidth, height: ceil(mRect.height)))
                    y += ceil(mRect.height) + 8
                }

                let plainBody = Md.plain(entry.body)
                if !plainBody.isEmpty {
                    let paragraphs = plainBody.components(separatedBy: "\n")
                    for p in paragraphs {
                        let text = p.isEmpty ? " " : p
                        let bAttr = NSAttributedString(string: text, attributes: [.font: bodyFont, .foregroundColor: ink])
                        let bRect = bAttr.boundingRect(with: CGSize(width: contentWidth, height: 10000), options: [.usesLineFragmentOrigin], context: nil)
                        ensureSpace(ceil(bRect.height) + 4)
                        bAttr.draw(in: CGRect(x: margin, y: y, width: contentWidth, height: ceil(bRect.height)))
                        y += ceil(bRect.height) + 4
                    }
                }
                y += 10
            }
        }

        let safeTitle = title.replacingOccurrences(of: "[^A-Za-z0-9_-]", with: "-", options: .regularExpression)
        let outURL = FileManager.default.temporaryDirectory.appendingPathComponent("\(safeTitle.isEmpty ? "Journal" : safeTitle).pdf")
        do {
            try pdfData.write(to: outURL, options: .atomic)
            return outURL
        } catch {
            return nil
        }
    }
}
