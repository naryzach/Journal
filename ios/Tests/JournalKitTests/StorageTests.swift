import XCTest
@testable import JournalKit

/// What must not go wrong with the journal on the phone and with its backups.
final class StorageTests: XCTestCase {
    private var folder = URL(fileURLWithPath: "/")

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("JournalStorage-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    private func repository(_ name: String = "a") -> JournalRepository {
        JournalRepository(baseDirectory: folder.appendingPathComponent(name, isDirectory: true))
    }

    private func file(_ path: String) -> URL { folder.appendingPathComponent(path) }

    private func write(_ text: String, to path: String) throws {
        try FileManager.default.createDirectory(at: file(path).deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file(path))
    }

    /// A zip with these files.
    private func zip(_ files: [String: Data]) throws -> Data {
        let target = file("\(UUID().uuidString).zip")
        let writer = try ZipWriter(to: target)
        for (name, data) in files.sorted(by: { $0.key < $1.key }) { try writer.add(name, data) }
        try writer.finish()
        return try Data(contentsOf: target)
    }

    // MARK: - The data file

    func testADamagedFileIsKeptAndReported() throws {
        try write("{\"entries\": [", to: "a/journal.json")
        let repo = repository()
        XCTAssertTrue(repo.entries.isEmpty)
        guard case .damaged(let kept)? = repo.dataFile.problem else { return XCTFail("\(String(describing: repo.dataFile.problem))") }
        XCTAssertTrue(FileManager.default.fileExists(atPath: file("a/\(kept)").path), kept)
        // And the app goes on working.
        repo.saveEntry(JournalEntry(id: "new", journalId: "personal", title: "After"))
        XCTAssertEqual(repository().entries.map(\.id), ["new"])
    }

    func testOneBrokenEntryDoesNotTakeTheOthersWithIt() throws {
        try write("""
        {"entries": [
          {"id": "good", "journalId": "personal", "title": "Kept", "createdAt": 1700000000000, "mood": 99, "attachments": [{"fileName": "../../x"}]},
          {"title": "No id"},
          {"id": "good", "journalId": "gone", "title": "Newer copy", "createdAt": 9223372036854775807}
        ], "notebooks": []}
        """, to: "a/journal.json")
        let repo = repository()
        XCTAssertEqual(repo.entries.map(\.title), ["Newer copy"])
        XCTAssertEqual(repo.entries.first?.journalId, repo.notebooks.first?.id)
        XCTAssertTrue(EpochDay.isSane(try XCTUnwrap(repo.entries.first).dayEpoch))
        XCTAssertTrue(FileManager.default.fileExists(atPath: file("a/journal-incomplete.json").path))
    }

    func testChangesThatWaitAreWrittenWhenTheAppLeaves() throws {
        let place = folder.appendingPathComponent("late", isDirectory: true)
        let repo = JournalRepository(baseDirectory: place, saveDelay: 60)
        repo.saveEntry(JournalEntry(id: "e", journalId: "personal", title: "Soon"))
        XCTAssertTrue(JournalRepository(baseDirectory: place).entries.isEmpty)
        repo.flush()
        XCTAssertEqual(JournalRepository(baseDirectory: place).entries.map(\.title), ["Soon"])
    }

    func testPhotosGoWithTheLastEntryThatUsesThem() throws {
        let repo = repository()
        let name = try repo.saveMedia(data: Data("photo".utf8), fileExtension: "jpg")
        let place = repo.mediaURL(for: name).path
        repo.saveEntry(JournalEntry(id: "e", journalId: "personal", title: "Lake", attachments: [JournalAttachment(entryId: "e", fileName: name)]))
        let copy = try XCTUnwrap(repo.duplicateEntry(id: "e"))
        repo.permanentlyDeleteEntry(id: "e")
        XCTAssertTrue(FileManager.default.fileExists(atPath: place))
        var edited = copy
        edited.attachments = []
        repo.saveEntry(edited)
        XCTAssertFalse(FileManager.default.fileExists(atPath: place))
    }

    // MARK: - Backups of the Android app, and for it

    private func androidBackup(format: Int = 1) throws -> Data {
        try zip([
            "manifest.json": Data(#"{"format": \#(format), "app": "Journal", "createdAt": 1700000000000, "appVersion": "1.1.5", "entryCount": 1, "mediaCount": 1, "includesMedia": true}"#.utf8),
            "journals.json": Data(#"[{"id": "j1", "name": "Work", "color": -12616341, "sortOrder": 0, "createdAt": 1}]"#.utf8),
            "templates.json": Data(###"[{"id": "t1", "name": "Day", "title": "", "body": "## Day", "tags": "work,home", "sortOrder": 0}]"###.utf8),
            "habits.json": Data(#"[{"id": "h1", "name": "Read", "description": "", "color": -13730510, "icon": "📚", "type": 1, "targetValue": 20.5, "unit": "pages", "frequencyType": 1, "daysOfWeek": 31, "targetDaysPerWeek": 7, "reminderTime": null, "archived": false, "sortOrder": 0, "createdAt": 1, "journalLinked": false}]"#.utf8),
            "habit_records.json": Data(#"[{"id": "r1", "habitId": "h1", "dayEpoch": 20000, "value": 12.0, "completed": false, "notes": "", "updatedAt": 1}]"#.utf8),
            "settings.json": Data(#"{"theme": "s:DARK", "serif": "b:false", "week_start": "i:1", "rem_enabled": "b:true", "rem_hour": "i:21", "rem_days": "i:31", "something_new": "s:?"}"#.utf8),
            "entries.jsonl": Data("""
            {"id":"e1","journalId":"j1","title":"Ünïcode 🌲","body":"Line\\n- [ ] task","createdAt":1700000000000,"zoneId":"Europe/Berlin","updatedAt":1700000000000,"mood":4,"starred":true,"placeName":"Lake","latitude":47.5,"longitude":-122.25,"weather":"Clear","deletedAt":null,"tags":["work"],"people":["Kim"],"attachments":[{"id":"a1","kind":0,"fileName":"p.jpg","mime":"image/jpeg","sizeBytes":5,"durationMs":0,"width":1,"height":1,"caption":"","sortOrder":0,"createdAt":1}]}

            not an entry
            """.utf8),
            "media/p.jpg": Data("photo".utf8),
            "media/../evil.txt": Data("x".utf8),
        ])
    }

    func testABackupOfTheAndroidApp() throws {
        let repo = repository()
        let report = try repo.importArchiveData(try androidBackup(), mode: .merge)
        XCTAssertEqual(report.added, 1)
        XCTAssertEqual(report.media, 1)
        XCTAssertEqual(report.unreadable, 2)
        let entry = try XCTUnwrap(repo.entries.first)
        XCTAssertEqual(entry.title, "Ünïcode 🌲")
        XCTAssertEqual(entry.zoneId, "Europe/Berlin")
        XCTAssertEqual(entry.mood, .good)
        XCTAssertEqual(entry.attachments.first?.entryId, "e1")
        XCTAssertEqual(try Data(contentsOf: repo.mediaURL(for: "p.jpg")), Data("photo".utf8))
        XCTAssertEqual(repo.notebooks.first { $0.id == "j1" }?.color, 0xFF3F7D6B)
        XCTAssertEqual(repo.templates.first?.tags, ["work", "home"])
        XCTAssertEqual(repo.habits.first?.targetValue, 20.5)
        XCTAssertEqual(repo.habitRecords.first?.value, 12)
        // The phone was empty, so the settings come along.
        XCTAssertEqual(repo.appSettings.theme, .dark)
        XCTAssertFalse(repo.appSettings.serif)
        XCTAssertEqual(repo.appSettings.reminderHour, 21)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file("a/evil.txt").path))

        // Once more: everything is there already.
        let again = try repo.importArchiveData(try androidBackup(), mode: .merge)
        XCTAssertEqual(again.added, 0)
        XCTAssertEqual(repo.entries.count, 1)
    }

    func testTheAndroidAppCanReadWhatIsWrittenHere() throws {
        let repo = repository()
        repo.saveHabit(Habit(id: "h", name: "Read", color: 0xFFE53935))
        repo.updateSettings { $0.theme = .dark; $0.weekStart = 7 }
        repo.saveEntry(JournalEntry(id: "e", journalId: "personal", title: "Hi"))
        let zip = try ZipReader(try repo.exportZipArchive(includeMedia: true))
        for name in ["manifest.json", "journals.json", "templates.json", "habits.json", "habit_records.json", "settings.json", "entries.jsonl"] {
            XCTAssertTrue(zip.contains(name), name)
        }
        func object(_ name: String) throws -> Any { try JSONSerialization.jsonObject(with: try XCTUnwrap(try zip.read(name))) }
        // Colors are 32 bits with a sign there, and the settings a map of texts.
        for name in ["journals.json", "habits.json"] {
            for item in try XCTUnwrap(try object(name) as? [[String: Any]]) {
                let color = try XCTUnwrap(item["color"] as? Int)
                XCTAssertEqual(Int(Int32(truncatingIfNeeded: color)), color, name)
                XCTAssertLessThan(color, 0, name)
            }
        }
        let settings = try XCTUnwrap(try object("settings.json") as? [String: String])
        XCTAssertEqual(settings["theme"], "s:DARK")
        XCTAssertEqual(settings["week_start"], "i:7")
        XCTAssertEqual(settings["serif"], "b:true")
    }

    func testFilesThatAreNoBackupChangeNothing() throws {
        let repo = repository()
        repo.saveEntry(JournalEntry(id: "mine", journalId: "personal", title: "Mine"))
        let others: [(String, Data)] = [
            ("empty", Data()), ("text", Data("hello".utf8)), ("json", Data("{}".utf8)), ("zip", try zip(["a.txt": Data("x".utf8)])),
            ("newer", try androidBackup(format: 2)), ("cut off", try androidBackup().prefix(900)),
        ]
        for (name, data) in others {
            XCTAssertThrowsError(try repo.importArchiveData(data, mode: .replace), name)
            XCTAssertEqual(repo.entries.map(\.id), ["mine"], name)
        }
        XCTAssertThrowsError(try repo.importArchiveData(try androidBackup(format: 2), mode: .merge)) {
            XCTAssertEqual($0 as? ImportError, .newerVersion)
        }
    }

    func testReplacingAndMerging() throws {
        let old = repository("old")
        old.saveEntry(JournalEntry(id: "both", journalId: "personal", title: "Old"))
        old.saveEntry(JournalEntry(id: "onlyOld", journalId: "personal", title: "Only old"))
        let backup = try old.exportZipArchive()

        let repo = repository("new")
        repo.saveEntry(JournalEntry(id: "both", journalId: "personal", title: "Newer"))
        repo.saveEntry(JournalEntry(id: "onlyNew", journalId: "personal", title: "Only new"))
        let merged = try repo.importArchiveData(backup, mode: .merge)
        XCTAssertEqual(merged.added, 1)
        XCTAssertEqual(Set(repo.entries.map(\.title)), ["Newer", "Only old", "Only new"])
        let replaced = try repo.importArchiveData(backup, mode: .replace)
        XCTAssertEqual(replaced.added, 2)
        XCTAssertEqual(Set(repo.entries.map(\.title)), ["Old", "Only old"])
    }

    func testAZipWithADamagedPhoto() throws {
        var data = try zip(["manifest.json": Data("{}".utf8), "entries.jsonl": Data(), "media/p.jpg": Data(repeating: 65, count: 500)])
        let reader = try ZipReader(data)
        XCTAssertEqual(try reader.read("media/p.jpg")?.count, 500)
        XCTAssertNil(try reader.read("nothing"))
        // One byte of the size in the local header doesn't matter, but one of the content does.
        let place = try XCTUnwrap(data.range(of: Data("media/p.jpg".utf8))).upperBound + 3
        data[place] ^= 0xFF
        let damaged = try ZipReader(data)
        XCTAssertThrowsError(try damaged.read("media/p.jpg"))
    }

    // MARK: - Numbers and streaks

    func testNumbersAsPeopleTypeThem() {
        XCTAssertEqual(JournalFmt.parseNumber("2,5"), 2.5)
        XCTAssertEqual(JournalFmt.parseNumber(" 12 "), 12)
        for text in ["", "abc", "1e999", "nan", "inf"] { XCTAssertNil(JournalFmt.parseNumber(text), text) }
        XCTAssertFalse(JournalFmt.number(.infinity).isEmpty)
        XCTAssertFalse(JournalFmt.compactNumber(1e300).isEmpty)
    }

    func testAStreakOfMoreThanAYear() {
        let habit = Habit(id: "h", name: "Walk")
        let today = EpochDay.from(year: 2026, month: 12, day: 25)
        let records = (0..<500).map { HabitRecord(habitId: "h", dayEpoch: today - Int64($0), value: 1, completed: true) }
        let streaks = JournalHabit.calculateStreaks(habit: habit, records: records, todayEpoch: today)
        XCTAssertEqual(streaks.current, 500)
        XCTAssertEqual(streaks.best, 500)
        // No day of the week at all is no reason to look for one for ever.
        let never = Habit(id: "n", name: "Never", frequencyType: .specificDays, daysOfWeek: 0)
        XCTAssertEqual(JournalHabit.calculateStreaks(habit: never, records: [], todayEpoch: today).current, 0)
    }
}
