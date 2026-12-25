import XCTest
@testable import JournalKit

final class JournalKitParityTests: XCTestCase {

    // MARK: - Local EpochDay (Fixes UTC Bug)

    func testLocalEpochDayDiffersFromUTCAtLateEvening() {
        // 2026-12-24 22:00 PST (UTC-8) == 2026-12-25 06:00 UTC
        let pst = TimeZone(secondsFromGMT: -8 * 3600)!
        let utc = TimeZone(secondsFromGMT: 0)!
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = pst
        let date = cal.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 22, minute: 0))!

        let localDay = EpochDay.from(date: date, timeZone: pst)
        let utcDay = EpochDay.from(date: date, timeZone: utc)
        XCTAssertEqual(localDay, EpochDay.from(year: 2026, month: 12, day: 24))
        XCTAssertEqual(utcDay, EpochDay.from(year: 2026, month: 12, day: 25))
        XCTAssertEqual(utcDay - localDay, 1)
    }

    func testEpochDayRoundTripAndIsoWeekday() {
        // 1970-01-01 was Thursday (ISO 4)
        XCTAssertEqual(EpochDay.from(year: 1970, month: 1, day: 1), 0)
        XCTAssertEqual(EpochDay.isoWeekday(for: 0), 4)

        let d = EpochDay.from(year: 2024, month: 2, day: 29) // leap day
        let comps = EpochDay.components(for: d)
        XCTAssertEqual(comps.year, 2024)
        XCTAssertEqual(comps.month, 2)
        XCTAssertEqual(comps.day, 29)
        XCTAssertEqual(EpochDay.isoString(for: d), "2024-02-29")
        XCTAssertEqual(EpochDay.parseIso("2024-02-29"), d)
    }

    // MARK: - JournalHabit Auto-Completion (Yes/No & Numeric Words, Past-Day Non-Regression)

    func testJournalHabitYesNoCompletionAndLowering() {
        let habit = Habit(id: "h1", name: "Daily journal", type: .yesNo, targetValue: 1.0, journalLinked: true)

        // Writing an entry completes it
        let act1 = JournalHabit.plan(habit: habit, existing: nil, day: JournalDay(entries: 1, words: 12), mayLower: true)
        XCTAssertEqual(act1, .write(value: 1.0, completed: true))

        // Already completed stays keep
        let existing = HabitRecord(habitId: "h1", dayEpoch: 100, value: 1.0, completed: true)
        let act2 = JournalHabit.plan(habit: habit, existing: existing, day: JournalDay(entries: 1, words: 12), mayLower: true)
        XCTAssertEqual(act2, .keep)

        // Deleting today's entry removes record if no notes
        let act3 = JournalHabit.plan(habit: habit, existing: existing, day: JournalDay(entries: 0, words: 0), mayLower: true)
        XCTAssertEqual(act3, .remove)

        // Deleting today's entry preserves notes by clearing value/completed
        let withNote = HabitRecord(habitId: "h1", dayEpoch: 100, value: 1.0, completed: true, notes: "felt great")
        let act4 = JournalHabit.plan(habit: habit, existing: withNote, day: JournalDay(entries: 0, words: 0), mayLower: true)
        XCTAssertEqual(act4, .write(value: 0.0, completed: false))

        // Past day (mayLower == false) NEVER erases historical streak!
        let act5 = JournalHabit.plan(habit: habit, existing: existing, day: JournalDay(entries: 0, words: 0), mayLower: false)
        XCTAssertEqual(act5, .keep)
    }

    func testJournalHabitNumericWordCountingAndNonRegression() {
        let habit = Habit(id: "h2", name: "Write 200 words", type: .numeric, targetValue: 200, unit: "words", journalLinked: true)

        // Partial progress
        let p1 = JournalHabit.plan(habit: habit, existing: nil, day: JournalDay(entries: 1, words: 120), mayLower: true)
        XCTAssertEqual(p1, .write(value: 120, completed: false))

        // Reaching target completes it
        let p2 = JournalHabit.plan(habit: habit, existing: HabitRecord(habitId: "h2", dayEpoch: 100, value: 120, completed: false), day: JournalDay(entries: 1, words: 250), mayLower: true)
        XCTAssertEqual(p2, .write(value: 250, completed: true))

        // Shortening today's entry lowers today's count
        let doneRec = HabitRecord(habitId: "h2", dayEpoch: 100, value: 250, completed: true)
        let p3 = JournalHabit.plan(habit: habit, existing: doneRec, day: JournalDay(entries: 1, words: 100), mayLower: true)
        XCTAssertEqual(p3, .write(value: 100, completed: false))

        // Shortening a past day NEVER lowers existing count
        let p4 = JournalHabit.plan(habit: habit, existing: doneRec, day: JournalDay(entries: 1, words: 100), mayLower: false)
        XCTAssertEqual(p4, .keep)

        // Raising a past day DOES raise it
        let p5 = JournalHabit.plan(habit: habit, existing: doneRec, day: JournalDay(entries: 2, words: 350), mayLower: false)
        XCTAssertEqual(p5, .write(value: 350, completed: true))
    }

    func testHabitScheduledDaysAndStreaks() {
        // Mon/Wed/Fri = bits 0, 2, 4 => 1 + 4 + 16 = 21
        let mwf = Habit(id: "mwf", name: "Run", frequencyType: .specificDays, daysOfWeek: 21)
        let mon = EpochDay.from(year: 2026, month: 6, day: 1) // Monday
        XCTAssertTrue(JournalHabit.isScheduledOn(mwf, dayEpoch: mon))
        XCTAssertFalse(JournalHabit.isScheduledOn(mwf, dayEpoch: mon + 1)) // Tue
        XCTAssertTrue(JournalHabit.isScheduledOn(mwf, dayEpoch: mon + 2)) // Wed

        // Completing Mon and Wed counts as streak 2 on Thu (skipping rest days Tue/Thu)
        let recs = [
            HabitRecord(habitId: "mwf", dayEpoch: mon, completed: true),
            HabitRecord(habitId: "mwf", dayEpoch: mon + 2, completed: true),
        ]
        let streaks = JournalHabit.calculateStreaks(habit: mwf, records: recs, todayEpoch: mon + 3)
        XCTAssertEqual(streaks.current, 2)
        XCTAssertEqual(streaks.best, 2)
    }

    // MARK: - Templates & Prompts & TagNames

    func testTemplatesFillVariables() {
        let tz = TimeZone(secondsFromGMT: 0)!
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        let date = cal.date(from: DateComponents(year: 2026, month: 10, day: 13, hour: 14, minute: 5))!
        let filled = Templates.fill("On {weekday}, {date} at {time} ({year})", at: date, timeZone: tz, locale: Locale(identifier: "en_US_POSIX"))
        XCTAssertEqual(filled, "On Tuesday, Oct 13, 2026 at 2:05 PM (2026)")
    }

    func testTagNormalization() {
        XCTAssertEqual(TagNames.normalize(" #Morning Pages "), "morning-pages")
        XCTAssertEqual(TagNames.parse("Work, #side project; work"), ["work", "side-project"])
    }

    // MARK: - Markdown Checklist Toggling, List Continuation, Formatting, UndoStack

    func testMarkdownToggleTaskAndParsing() {
        let md = "# Today\n- [ ] Buy coffee\n- [x] Walk dog\n> A quote"
        let blocks = Md.parse(md)
        XCTAssertEqual(blocks.map(\.type), [.heading, .task, .task, .quote])
        XCTAssertFalse(blocks[1].checked)
        XCTAssertTrue(blocks[2].checked)

        let toggled = Md.toggleTask(md, line: 1)
        XCTAssertTrue(toggled.contains("- [x] Buy coffee"))
        let toggledBack = Md.toggleTask(toggled, line: 1)
        XCTAssertEqual(toggledBack, md)
    }

    func testMarkdownEditWrapPrefixCycleContinue() {
        // Wrap & unwrap bold
        let wrapped = MdEdit.wrap(text: "hello world", start: 6, end: 11, marker: "**")
        XCTAssertEqual(wrapped.text, "hello **world**")
        let unwrapped = MdEdit.wrap(text: wrapped.text, start: wrapped.selStart, end: wrapped.selEnd, marker: "**")
        XCTAssertEqual(unwrapped.text, "hello world")

        // Cycle heading
        let h1 = MdEdit.cycleHeading(text: "Title", cursor: 2)
        XCTAssertEqual(h1.text, "# Title")
        let h2 = MdEdit.cycleHeading(text: h1.text, cursor: 3)
        XCTAssertEqual(h2.text, "## Title")
        let h3 = MdEdit.cycleHeading(text: h2.text, cursor: 4)
        XCTAssertEqual(h3.text, "### Title")
        let h0 = MdEdit.cycleHeading(text: h3.text, cursor: 4)
        XCTAssertEqual(h0.text, "Title")

        // Smart list continuation on Enter
        let contBullet = MdEdit.continueList(text: "- first\n", cursor: 8)
        XCTAssertEqual(contBullet?.text, "- first\n- ")

        let contNum = MdEdit.continueList(text: "1. one\n", cursor: 7)
        XCTAssertEqual(contNum?.text, "1. one\n2. ")

        let contTask = MdEdit.continueList(text: "- [x] done\n", cursor: 11)
        XCTAssertEqual(contTask?.text, "- [x] done\n- [ ] ")

        // Empty list item ends the list
        let endList = MdEdit.continueList(text: "- first\n- \n", cursor: 11)
        XCTAssertEqual(endList?.text, "- first\n")
    }

    func testUndoStack() {
        let stack = UndoStack()
        stack.reset("a")
        stack.push("ab")
        stack.push("abc")
        XCTAssertTrue(stack.canUndo)
        XCTAssertEqual(stack.undo(), "ab")
        XCTAssertEqual(stack.undo(), "a")
        XCTAssertFalse(stack.canUndo)
        XCTAssertTrue(stack.canRedo)
        XCTAssertEqual(stack.redo(), "ab")
    }

    // MARK: - BackupCrypto & PinHasher

    func testBackupCryptoEncryptDecryptMultiChunkAndWrongPassphrase() throws {
        // Larger than 64 KiB to exercise multi-chunk GCM nonce & AAD verification
        let plain = Data((0..<150_000).map { UInt8($0 & 0xFF) })
        let enc = try BackupCrypto.encrypt(plain, passphrase: "correct-horse-battery", iterations: 5_000)
        XCTAssertTrue(BackupCrypto.isEncrypted(enc))

        let dec = try BackupCrypto.decrypt(enc, passphrase: "correct-horse-battery")
        XCTAssertEqual(dec, plain)

        XCTAssertThrowsError(try BackupCrypto.decrypt(enc, passphrase: "wrong-pass")) { err in
            XCTAssertEqual(err as? BackupCryptoError, .wrongPassphrase)
        }

        // Flip a byte in the last chunk -> must fail authentication
        var tampered = enc
        tampered[tampered.count - 5] ^= 0xFF
        XCTAssertThrowsError(try BackupCrypto.decrypt(tampered, passphrase: "correct-horse-battery"))
    }

    func testPinHasher() {
        let hashed = PinHasher.hash("1234", iterations: 5_000)
        XCTAssertTrue(PinHasher.verify("1234", stored: hashed))
        XCTAssertFalse(PinHasher.verify("4321", stored: hashed))
    }

    // MARK: - PinnedTls SHA-256 Matching

    func testPinnedTlsSha256Matching() {
        let sampleCertDer = Data("mock-x509-certificate-bytes".utf8)
        let fp = PinnedTls.fingerprint(derData: sampleCertDer)
        XCTAssertEqual(fp.split(separator: ":").count, 32) // 32 bytes = 256 bits
        XCTAssertTrue(PinnedTls.matches(derData: sampleCertDer, pinnedSha256: fp))
        XCTAssertTrue(PinnedTls.matches(derData: sampleCertDer, pinnedSha256: fp.lowercased()))
        XCTAssertFalse(PinnedTls.matches(derData: sampleCertDer, pinnedSha256: "00:11:22"))
        XCTAssertFalse(PinnedTls.matches(derData: sampleCertDer, pinnedSha256: ""))
    }

    // MARK: - Repository, ZipArchive, & End-to-End Journal-Linked Sync

    func testRepositoryDoesNotReseedEmptyJournalAndSyncsLinkedHabits() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("JournalTest-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let repo = JournalRepository(baseDirectory: tmpDir)
        XCTAssertTrue(repo.entries.isEmpty)

        // Add journal-linked habit
        let habit = Habit(id: "write-daily", name: "Write daily", type: .yesNo, journalLinked: true)
        repo.saveHabit(habit)

        // Save an entry today with an attachment
        let today = EpochDay.today()
        let att = JournalAttachment(entryId: "e1", kind: .photo, fileName: "pic.jpg", sizeBytes: 100)
        let entry = JournalEntry(id: "e1", journalId: "personal", title: "Hi", body: "Great morning walk", dayEpoch: today, attachments: [att])
        let completed = repo.saveEntry(entry, todayEpoch: today)
        XCTAssertEqual(completed.map(\.id), ["write-daily"])

        // Export encrypted ZIP archive, then restore into a fresh repo
        let zipData = try repo.exportZipArchive(includeMedia: false)
        let encrypted = try BackupCrypto.encrypt(zipData, passphrase: "secret", iterations: 5_000)

        let tmpDir2 = FileManager.default.temporaryDirectory.appendingPathComponent("JournalTest2-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmpDir2) }
        let repo2 = JournalRepository(baseDirectory: tmpDir2)
        let report = try repo2.importArchiveData(encrypted, passphrase: "secret", mode: .replace)
        XCTAssertEqual(report.added, 1)
        XCTAssertEqual(report.habitsImported, 1)
        XCTAssertEqual(repo2.entries.first?.attachments.first?.fileName, "pic.jpg")

        // Delete entry & reload -> must stay empty (never re-seed demo entries!)
        repo2.permanentlyDeleteEntry(id: "e1")
        let repo2Reloaded = JournalRepository(baseDirectory: tmpDir2)
        XCTAssertTrue(repo2Reloaded.entries.isEmpty)
    }
}
