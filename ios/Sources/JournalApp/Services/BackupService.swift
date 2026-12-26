import Foundation
import Network
import UIKit
#if canImport(JournalKit)
import JournalKit
#endif

/// Something to tell the user on the screen they are on.
public struct Notice: Equatable {
    public var text: String
    public var isError = false
}

/// A backup that waits for its passphrase.
struct LockedFile: Identifiable {
    let id = UUID()
    let url: URL
    let mode: ImportMode
    var wasWrong = false
}

/// Backups, imports and exports. They run beside the screens, one at a time, and go on for a while when the app is left.
@MainActor
public final class BackupService: ObservableObject {
    /// What is running now, in words.
    @Published public private(set) var job: String?
    public let backups: JournalBackups
    /// Called when a job has ended and the journal may be another one.
    public var onFinished: (() -> Void)?
    private let repository: JournalRepository

    public init(repository: JournalRepository) {
        self.repository = repository
        backups = JournalBackups(
            repository: repository,
            password: { KeychainStore.get(.webDavPassword) },
            passphrase: { KeychainStore.get(.backupPassphrase) }
        )
    }

    public func run<T>(_ title: String, _ work: @escaping () async throws -> T) async throws -> T {
        guard job == nil else { throw BackupError.failed("Something else is still running. Wait until it is done.") }
        job = title
        defer {
            job = nil
            onFinished?()
        }
        let task = Task.detached(priority: .userInitiated) { try await work() }
        let more = UIApplication.shared.beginBackgroundTask(withName: title) { task.cancel() }
        defer { if more != .invalid { UIApplication.shared.endBackgroundTask(more) } }
        return try await task.value
    }

    // MARK: - Backing up

    /// The automatic backup, when the app opens and when it leaves the screen. What came of it is shown on the backup screen.
    public func backUpIfDue() {
        guard job == nil else { return }
        let due = backups.duePlaces()
        guard !due.isEmpty else { return }
        // Asked for at once: when the app has just left the screen, iOS stops it a moment later.
        let more = UIApplication.shared.beginBackgroundTask(withName: "Backup")
        Task {
            defer { if more != .invalid { UIApplication.shared.endBackgroundTask(more) } }
            var places = due
            if places.contains(.server) {
                let network = await Self.network()
                if !network.isOnline || (repository.backupSettings.wifiOnly && network.costsMoney) { places.removeAll { $0 == .server } }
            }
            guard !places.isEmpty else { return }
            _ = try? await run("Backing up…") { [backups, places] in await backups.run(places: places, onlyIfChanged: true) }
        }
    }

    private static func network() async -> (isOnline: Bool, costsMoney: Bool) {
        await withCheckedContinuation { done in
            let monitor = NWPathMonitor()
            monitor.pathUpdateHandler = { path in
                monitor.pathUpdateHandler = nil
                monitor.cancel()
                done.resume(returning: (path.status == .satisfied, path.isExpensive))
            }
            monitor.start(queue: DispatchQueue(label: "Journal.network"))
        }
    }

    public func backUpNow() async -> Notice {
        let notice: Notice
        do {
            notice = Self.notice(try await run("Backing up…") { [backups] in await backups.run() })
        } catch {
            notice = Notice(text: JournalBackups.reason(error), isError: true)
        }
        if UIApplication.shared.applicationState != .active {
            ReminderManager.postBackupNotification(title: notice.isError ? "The backup failed" : "The backup is saved", body: notice.text)
        }
        return notice
    }

    private static func notice(_ outcomes: [BackupPlace: JournalBackups.Outcome]) -> Notice {
        var saved: [String] = []
        var failed: [String] = []
        var size: Int64 = 0
        for place in BackupPlace.allCases {
            switch outcomes[place] {
            case .saved(_, let bytes): (saved, size) = (saved + [place.label.lowercased()], bytes)
            case .failed(let reason): failed.append("\(place.label): \(reason)")
            case .unchanged, nil: break
            }
        }
        guard failed.isEmpty else {
            return Notice(text: (saved.isEmpty ? "" : "Saved to the \(saved.joined()), but not everywhere. ") + failed.joined(separator: " "), isError: true)
        }
        return Notice(text: "Backup saved to the \(saved.joined(separator: " and the ")) (\(JournalFmt.fileSize(size))).")
    }

    // MARK: - Bringing something in

    /// Takes over a backup or a text. Nil stands for an encrypted file: ask for its passphrase and call it again.
    /// The file is deleted when it is done with.
    func takeOver(_ file: URL, mode: ImportMode, passphrase: String? = nil, name: String? = nil) async -> Notice? {
        var isDone = true
        defer { if isDone { try? FileManager.default.removeItem(at: file) } }
        do {
            let fileName = name ?? file.lastPathComponent
            let report: ImportReport = try await run("Importing…") { [backups, repository] in
                if ["md", "markdown", "txt"].contains((fileName as NSString).pathExtension.lowercased()) {
                    guard let text = Self.text(in: try Data(contentsOf: file)) else { throw BackupError.failed("This text can't be read.") }
                    return repository.importMarkdownOrText(fileName: fileName, content: text)
                }
                return try backups.restore(file, passphrase: passphrase, mode: mode)
            }
            return Notice(text: "Imported: \(report.summary)")
        } catch BackupCryptoError.emptyPassphrase {
            isDone = false
            return nil
        } catch BackupCryptoError.wrongPassphrase {
            isDone = false
            return nil
        } catch {
            return Notice(text: "Nothing was imported. \(error.localizedDescription)", isError: true)
        }
    }

    private nonisolated static func text(in data: Data) -> String? {
        String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16) ?? String(data: data, encoding: .windowsCP1252)
    }

    // MARK: - Taking something out

    public func sharePdf(_ entries: [JournalEntry], title: String) async throws -> URL {
        let journals = repository.notebooks
        return try await run("Making the PDF…") { [repository] in
            try PdfBook(title: title, entries: entries, journals: journals, mediaURL: repository.mediaURL(for:)).write()
        }
    }

    public enum Export { case backup(encrypted: Bool), markdown, plainText, pdf }

    public func export(_ kind: Export) async throws -> URL {
        if case .pdf = kind {
            let entries = repository.entries.filter { $0.deletedAt == nil }.sorted { $0.createdAt < $1.createdAt }
            return try await sharePdf(entries, title: "Journal")
        }
        return try await run("Exporting…") { [repository] in
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Share-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let day = EpochDay.isoString(for: EpochDay.today())
            switch kind {
            case .backup(let encrypted):
                let file = folder.appendingPathComponent(BackupNames.forDate(encrypted: encrypted))
                guard encrypted else {
                    try repository.writeArchive(to: file)
                    return file
                }
                let plain = JournalRepository.temporaryFile("zip")
                defer { try? FileManager.default.removeItem(at: plain) }
                try repository.writeArchive(to: plain)
                try BackupCrypto.encrypt(plain, to: file, passphrase: KeychainStore.get(.backupPassphrase))
                return file
            case .markdown, .pdf:
                let file = folder.appendingPathComponent("Journal-\(day).md")
                try Data(repository.exportMarkdownBundle().utf8).write(to: file)
                return file
            case .plainText:
                let file = folder.appendingPathComponent("Journal-\(day).txt")
                try Data(repository.exportPlainTextBundle().utf8).write(to: file)
                return file
            }
        }
    }

    /// What was shared stays in temporary files until then, because the other app may still be reading it.
    public static func clearShared() {
        let folder = FileManager.default.temporaryDirectory
        let old = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for item in old where item.lastPathComponent.hasPrefix("Share-") { try? FileManager.default.removeItem(at: item) }
    }
}
