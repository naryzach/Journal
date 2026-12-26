import XCTest
@testable import JournalKit

/// Backups to two places at once, and what is kept of them.
final class JournalBackupsTests: XCTestCase {
    private var folder = URL(fileURLWithPath: "/")
    private var repository: JournalRepository!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("JournalBackups-\(UUID().uuidString)", isDirectory: true)
        for name in ["one", "two"] {
            try FileManager.default.createDirectory(at: folder.appendingPathComponent(name), withIntermediateDirectories: true)
        }
        repository = JournalRepository(baseDirectory: folder.appendingPathComponent("journal", isDirectory: true))
        repository.saveEntry(JournalEntry(id: "e", journalId: "personal", title: "Hello"))
        repository.updateBackupSettings {
            $0.folder.enabled = true
            $0.folder.path = "one"
            $0.webDav.enabled = true
            $0.webDav.url = "https://nas.example"
            $0.keepLast = 2
        }
    }

    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    /// The server is a folder here too. `broken` places can't be reached.
    private func backups(passphrase: String = "", broken: Set<BackupPlace> = []) -> JournalBackups {
        let folder = self.folder
        return JournalBackups(repository: repository, password: { "" }, passphrase: { passphrase }, connect: { place, _, _ in
            if broken.contains(place) { throw BackupError.failed("Not there.") }
            return FolderDestination(bookmark: nil, path: folder.appendingPathComponent(place == .folder ? "one" : "two").path, label: place.label)
        })
    }

    private func files(_ name: String) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.appendingPathComponent(name).path)) ?? []).sorted()
    }

    private func isSaved(_ outcome: JournalBackups.Outcome?) -> Bool {
        if case .saved? = outcome { return true }
        return false
    }

    func testOnePlaceThatFailsDoesNotStopTheOther() async throws {
        let outcomes = await backups(broken: [.server]).run()
        XCTAssertEqual(outcomes[.server], .failed("Not there."))
        XCTAssertTrue(isSaved(outcomes[.folder]))
        XCTAssertEqual(files("one").count, 1)
        let settings = repository.backupSettings
        XCTAssertFalse(settings.webDav.lastOk)
        XCTAssertEqual(settings.webDav.lastMessage, "Not there.")
        XCTAssertTrue(settings.folder.lastOk)
        XCTAssertTrue(settings.folder.lastMessage.contains("1 entry"), settings.folder.lastMessage)
    }

    func testOnlyWhatIsNewAndOnlyTheLastOnes() async throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let backups = backups()
        for step in 0..<4 {
            repository.saveEntry(JournalEntry(id: "e\(step)", journalId: "personal", title: "Day \(step)"))
            let outcomes = await backups.run(onlyIfChanged: true, now: start.addingTimeInterval(Double(step) * 60))
            XCTAssertTrue(isSaved(outcomes[.folder]), "\(outcomes)")
        }
        XCTAssertEqual(files("one").count, 2)
        XCTAssertEqual(files("one"), files("two"))
        let same = await backups.run(onlyIfChanged: true, now: start.addingTimeInterval(600))
        XCTAssertEqual(same, [.folder: .unchanged, .server: .unchanged])
        // Asked for by hand it is made anyway, and only in the place that was asked for.
        let byHand = await backups.run(places: [.folder], now: start.addingTimeInterval(700))
        XCTAssertEqual(Array(byHand.keys), [.folder])
        XCTAssertNotEqual(files("one"), files("two"))
    }

    func testAnEmptyJournalPushesNothingOut() async throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let backups = backups()
        for step in 0..<2 { _ = await backups.run(now: start.addingTimeInterval(Double(step) * 60)) }
        repository.permanentlyDeleteEntry(id: "e")
        XCTAssertEqual(backups.duePlaces(), [])
        for step in 2..<4 { _ = await backups.run(now: start.addingTimeInterval(Double(step) * 60)) }
        XCTAssertEqual(files("one").count, 4)
    }

    func testEncryptedThereAndBack() async throws {
        repository.updateBackupSettings { $0.encrypt = true }
        let without = await backups().run()
        guard case .failed? = without[.folder] else { return XCTFail("A backup without its passphrase") }
        XCTAssertEqual(files("one"), [])

        let backups = backups(passphrase: "a long one")
        let outcomes = await backups.run()
        XCTAssertTrue(isSaved(outcomes[.folder]))
        let there = try await backups.list(.folder)
        let first = try XCTUnwrap(there.first)
        XCTAssertTrue(BackupNames.isEncrypted(first.name))
        let file = try await backups.download(first, from: .folder)
        defer { try? FileManager.default.removeItem(at: file) }
        XCTAssertNil(try? ZipReader(try Data(contentsOf: file)))

        repository.permanentlyDeleteEntry(id: "e")
        // The stored passphrase of this phone doesn't fit: it has to be asked for.
        let other = self.backups(passphrase: "another")
        XCTAssertThrowsError(try other.restore(file, mode: .merge)) { XCTAssertEqual($0 as? BackupCryptoError, .emptyPassphrase) }
        XCTAssertThrowsError(try other.restore(file, passphrase: "wrong", mode: .merge)) { XCTAssertEqual($0 as? BackupCryptoError, .wrongPassphrase) }
        XCTAssertEqual(try other.restore(file, passphrase: "a long one", mode: .merge).added, 1)
        XCTAssertEqual(repository.entries.map(\.title), ["Hello"])
    }

    func testWhenABackupIsDue() {
        let hour: Int64 = 3_600_000
        let now: Int64 = 1_800_000_000_000
        func due(_ auto: AutoBackup, _ ago: Int64, ok: Bool = true) -> Bool {
            JournalBackups.isDue(auto, lastAt: now - ago, lastOk: ok, nowMs: now)
        }
        XCTAssertFalse(due(.off, 1000 * hour))
        XCTAssertTrue(due(.daily, now))
        XCTAssertFalse(due(.daily, 19 * hour))
        XCTAssertTrue(due(.daily, 21 * hour))
        XCTAssertFalse(due(.weekly, 100 * hour))
        XCTAssertTrue(due(.weekly, 165 * hour))
        XCTAssertTrue(due(.afterWriting, 1))
        // One that failed is tried again soon, but not at once.
        XCTAssertFalse(due(.afterWriting, hour / 6, ok: false))
        XCTAssertTrue(due(.weekly, hour, ok: false))
        // The clock was set back.
        XCTAssertTrue(due(.daily, -hour))
    }

    func testAFolderThatIsGone() async throws {
        repository.updateBackupSettings { $0.webDav.enabled = false; $0.folder.path = "/nowhere/at/all" }
        let backups = JournalBackups(repository: repository, password: { "" }, passphrase: { "" })
        let outcomes = await backups.run()
        guard case .failed(let reason)? = outcomes[.folder] else { return XCTFail("\(outcomes)") }
        XCTAssertTrue(reason.contains("Choose it again"), reason)
        XCTAssertEqual(outcomes.count, 1)
    }

    func testAddressesOfServers() throws {
        XCTAssertEqual(try WebDavDestination.parse(" nas.local:5006/dav/ ").absoluteString, "https://nas.local:5006/dav")
        for bad in ["", "http://nas.local", "ftp://nas", "https://", "https://a b"] {
            XCTAssertThrowsError(try WebDavDestination.parse(bad), bad)
        }
    }
}
