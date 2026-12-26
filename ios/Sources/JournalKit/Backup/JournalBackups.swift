import Foundation
import CryptoKit

/// The two places a backup can go to. Both can be on at once.
public enum BackupPlace: String, CaseIterable, Identifiable, Sendable {
    case server, folder

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .server: return "Server"
        case .folder: return "Folder"
        }
    }
}

/// Makes full backups in the places that are switched on, and brings them back.
/// What came of it is noted in the settings, separately for each place.
public final class JournalBackups: @unchecked Sendable {
    public enum Outcome: Equatable, Sendable {
        case saved(name: String, sizeBytes: Int64)
        /// Nothing is new since the last backup in this place.
        case unchanged
        case failed(String)
    }

    private let repository: JournalRepository
    private let password: @Sendable () -> String
    private let passphrase: @Sendable () -> String
    private let connect: (@Sendable (BackupPlace, BackupSettings, String) throws -> BackupDestination)?

    /// - Parameters:
    ///   - password: the one for the server.
    ///   - passphrase: the one that backups are encrypted with.
    ///   - connect: takes the place of the real destinations in tests.
    public init(
        repository: JournalRepository,
        password: @escaping @Sendable () -> String,
        passphrase: @escaping @Sendable () -> String,
        connect: (@Sendable (BackupPlace, BackupSettings, String) throws -> BackupDestination)? = nil
    ) {
        self.repository = repository
        self.password = password
        self.passphrase = passphrase
        self.connect = connect
    }

    // MARK: - Where

    public func destination(_ place: BackupPlace, settings: BackupSettings? = nil, password: String? = nil) throws -> BackupDestination {
        let settings = settings ?? repository.backupSettings
        let secret = password ?? (place == .server ? self.password() : "")
        if let connect { return try connect(place, settings, secret) }
        switch place {
        case .server:
            guard settings.webDav.isConfigured else { throw BackupError.notSetUp }
            return try WebDavDestination(
                address: settings.webDav.url, user: settings.webDav.user, password: secret, folder: settings.webDav.folder,
                trustedCertSha256: settings.webDav.trustedCertSha256
            )
        case .folder:
            guard settings.folder.isConfigured else { throw BackupError.notSetUp }
            return FolderDestination(bookmark: settings.folder.bookmark, path: settings.folder.path, label: settings.folder.label)
        }
    }

    public static func activePlaces(_ settings: BackupSettings) -> [BackupPlace] {
        BackupPlace.allCases.filter { $0 == .server ? settings.webDav.isActive : settings.folder.isActive }
    }

    // MARK: - When

    private static let hour: Int64 = 3_600_000
    /// How long to wait before a backup that failed is tried again by itself.
    private static let retryMs: Int64 = 15 * 60_000

    /// The places that an automatic backup should go to now. It is asked when the app opens and when it leaves the screen.
    public func duePlaces(now: Date = Date()) -> [BackupPlace] {
        let settings = repository.backupSettings
        guard settings.auto != .off, !repository.dataFile.isBlocked else { return [] }
        let data = repository.snapshot
        guard !data.entries.isEmpty || !data.habits.isEmpty else { return [] }
        let nowMs = Int64(now.timeIntervalSince1970 * 1000)
        return Self.activePlaces(settings).filter { place in
            let last = place == .server ? (settings.webDav.lastAt, settings.webDav.lastOk) : (settings.folder.lastAt, settings.folder.lastOk)
            return Self.isDue(settings.auto, lastAt: last.0, lastOk: last.1, nowMs: nowMs)
        }
    }

    static func isDue(_ auto: AutoBackup, lastAt: Int64, lastOk: Bool, nowMs: Int64) -> Bool {
        guard auto != .off else { return false }
        if lastAt <= 0 { return true }
        // A clock that was set back must not hold off the backups for ever.
        let since = nowMs >= lastAt ? nowMs - lastAt : Int64.max
        if !lastOk { return since >= retryMs }
        switch auto {
        case .off: return false
        // Whether anything is new is found out when the backup is made.
        case .afterWriting: return true
        case .daily: return since >= 20 * hour
        case .weekly: return since >= (7 * 24 - 4) * hour
        }
    }

    // MARK: - Doing it

    /// Tells whether a backup would contain anything new.
    private static func fingerprint(_ data: JournalDatabasePayload, _ settings: AppSettings, _ backup: BackupSettings) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        var content = data
        // Which journal is being looked at is not part of the content.
        content.activeNotebookId = nil
        guard let a = try? encoder.encode(content), let b = try? encoder.encode(PortableSettings(settings)) else { return "" }
        var hash = SHA256()
        hash.update(data: a)
        hash.update(data: b)
        hash.update(data: Data("media \(backup.includeMedia) encrypted \(backup.encrypt)".utf8))
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Makes one backup and puts it in all the places. A place that can't be reached doesn't keep it from the other one.
    /// - Parameter places: only these. Nil stands for all that are switched on.
    public func run(
        places only: [BackupPlace]? = nil, onlyIfChanged: Bool = false, now: Date = Date(),
        progress: (@Sendable (BackupPlace) -> Void)? = nil
    ) async -> [BackupPlace: Outcome] {
        let settings = repository.backupSettings
        let places = Self.activePlaces(settings).filter { only?.contains($0) ?? true }
        guard !places.isEmpty else { return [:] }
        guard !repository.dataFile.isBlocked else {
            return note(places, .failed("Your journal could not be read when the app started, so there is nothing to back up. Open the app again."), at: now)
        }

        let data = repository.snapshot
        let print = Self.fingerprint(data, repository.appSettings, settings)
        var outcomes: [BackupPlace: Outcome] = [:]
        var open: [BackupPlace] = []
        for place in places {
            let last = place == .server
                ? (settings.webDav.lastAt, settings.webDav.lastOk, settings.webDav.lastFingerprint)
                : (settings.folder.lastAt, settings.folder.lastOk, settings.folder.lastFingerprint)
            if onlyIfChanged, last.0 > 0, last.1, !print.isEmpty, last.2 == print { outcomes[place] = .unchanged } else { open.append(place) }
        }
        guard !open.isEmpty else { return outcomes }

        let zip = JournalRepository.temporaryFile("zip")
        let sealed = JournalRepository.temporaryFile("enc")
        defer {
            try? FileManager.default.removeItem(at: zip)
            try? FileManager.default.removeItem(at: sealed)
        }
        let file: URL
        do {
            let phrase = settings.encrypt ? passphrase() : ""
            if settings.encrypt, phrase.isEmpty {
                throw BackupError.failed("The passphrase for the backups is missing on this phone. Enter it again.")
            }
            try repository.writeArchive(to: zip, includeMedia: settings.includeMedia)
            if settings.encrypt {
                try BackupCrypto.encrypt(zip, to: sealed, passphrase: phrase)
                file = sealed
            } else {
                file = zip
            }
        } catch {
            return outcomes.merging(note(open, .failed(Self.reason(error)), at: now)) { $1 }
        }

        let name = BackupNames.forDate(now, encrypted: settings.encrypt)
        let size = ((try? FileManager.default.attributesOfItem(atPath: file.path))?[.size] as? NSNumber)?.int64Value ?? 0
        // An empty journal must not push out the backups of a full one.
        let keep = data.entries.isEmpty && data.habits.isEmpty ? nil : max(1, settings.keepLast)
        var message = "Saved \(JournalFmt.fileSize(size)): \(JournalFmt.count(data.entries.filter { $0.deletedAt == nil }.count, "entry"))"
        if settings.encrypt { message += ", encrypted" }
        for place in open {
            progress?(place)
            do {
                try await put(file, size: size, as: name, into: destination(place, settings: settings), keep: keep)
                outcomes.merge(note([place], .saved(name: name, sizeBytes: size), at: now, message: message, fingerprint: print)) { $1 }
            } catch {
                outcomes.merge(note([place], .failed(Self.reason(error)), at: now)) { $1 }
            }
        }
        return outcomes
    }

    /// Checks that all of it arrived, and removes the oldest ones.
    private func put(_ file: URL, size: Int64, as name: String, into place: BackupDestination, keep: Int?) async throws {
        try Task.checkCancellation()
        try await place.upload(file, as: name)
        let there = try await place.list()
        guard let arrived = there.first(where: { $0.name == name }) else {
            throw BackupError.failed("The backup was sent, but it isn't there.")
        }
        // Some servers don't tell the size.
        if arrived.sizeBytes > 0, arrived.sizeBytes != size {
            try? await place.delete(arrived)
            throw BackupError.failed("Only a part of the backup arrived.")
        }
        guard let keep else { return }
        for old in there.sorted(by: { $0.name > $1.name }).dropFirst(keep) where old.name != name {
            try? await place.delete(old)
        }
    }

    private func note(
        _ places: [BackupPlace], _ outcome: Outcome, at now: Date, message: String = "", fingerprint: String? = nil
    ) -> [BackupPlace: Outcome] {
        let time = Int64(now.timeIntervalSince1970 * 1000)
        var isOk = true
        var text = message
        if case .failed(let reason) = outcome { (isOk, text) = (false, reason) }
        repository.updateBackupSettings { settings in
            for place in places {
                switch place {
                case .server:
                    settings.webDav.lastAt = time
                    settings.webDav.lastOk = isOk
                    settings.webDav.lastMessage = text
                    if let fingerprint { settings.webDav.lastFingerprint = fingerprint }
                case .folder:
                    settings.folder.lastAt = time
                    settings.folder.lastOk = isOk
                    settings.folder.lastMessage = text
                    if let fingerprint { settings.folder.lastFingerprint = fingerprint }
                }
            }
        }
        repository.flush()
        return Dictionary(uniqueKeysWithValues: places.map { ($0, outcome) })
    }

    public static func reason(_ error: Error) -> String {
        error is CancellationError ? "The backup broke off. Keep Journal open until it is done." : error.localizedDescription
    }

    // MARK: - Bringing it back

    public func list(_ place: BackupPlace) async throws -> [BackupFile] {
        try await destination(place).list()
    }

    public func delete(_ backup: BackupFile, from place: BackupPlace) async throws {
        try await destination(place).delete(backup)
    }

    /// Fetches a backup into a temporary file, that the caller deletes.
    public func download(_ backup: BackupFile, from place: BackupPlace) async throws -> URL {
        let file = JournalRepository.temporaryFile("backup")
        do {
            try await destination(place).download(backup, to: file)
            return file
        } catch {
            try? FileManager.default.removeItem(at: file)
            throw error
        }
    }

    /// Takes over a backup. Without a passphrase the stored one is tried, and `emptyPassphrase` says that another one is needed.
    public func restore(_ file: URL, passphrase given: String? = nil, mode: ImportMode) throws -> ImportReport {
        defer { repository.flush() }
        guard JournalRepository.isEncrypted(file) else { return try repository.importArchive(from: file, mode: mode) }
        do {
            return try repository.importArchive(from: file, passphrase: given ?? passphrase(), mode: mode)
        } catch BackupCryptoError.wrongPassphrase where given == nil {
            // The stored one was only a guess.
            throw BackupCryptoError.emptyPassphrase
        }
    }
}
