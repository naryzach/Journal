import XCTest

/// Goes through the app like a person would, and saves a picture of every screen.
/// The tests run in the order of their names on a new simulator, and each one goes on with the data of the one before.
final class ScreensTest: XCTestCase {
    private let app = XCUIApplication()
    private var isReporting = false

    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        app.launch()
    }

    override func tearDown() { XCUIDevice.shared.orientation = .portrait }

    /// Leaves the reason and what was on the screen next to the pictures. The build prints it.
    override func record(_ issue: XCTIssue) {
        // SwiftUI says this about its own bar above the keyboard, which has no size yet when it comes up.
        // It is left out before the app is asked for anything, because asking can bring up the next message.
        if issue.compactDescription.contains("Invalid frame dimension") { return }
        let folder = ProcessInfo.processInfo.environment["SCREENS"]
        if let folder, isReporting {
            // Something went wrong while the reason was being written down. Without this, nobody would know what.
            let file = URL(fileURLWithPath: folder).appendingPathComponent("problem-\(name.suffix(14).filter(\.isLetter))-\(ProcessInfo.processInfo.processIdentifier).txt")
            try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
            try? Data("\(name), while reporting: \(issue.compactDescription)\n".utf8).write(to: file)
        }
        if let folder, !isReporting {
            isReporting = true
            defer { isReporting = false }
            let width = Int(min(app.frame.width, app.frame.height))
            let line = issue.sourceCodeContext.location?.lineNumber ?? 0
            let report = "\(name) on \(width), line \(line): \(issue.compactDescription)\n\(app.debugDescription)\n"
            try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
            try? Data(report.utf8).write(to: URL(fileURLWithPath: folder).appendingPathComponent("problem-\(width)-\(name.suffix(14).filter(\.isLetter))-\(line).txt"))
        }
        super.record(issue)
    }

    // MARK: - Helpers

    private func picture(_ name: String, after seconds: Double = 0.7) {
        Thread.sleep(forTimeInterval: seconds)
        guard let folder = ProcessInfo.processInfo.environment["SCREENS"] else { return }
        let size = app.frame.size
        let file = "\(Int(min(size.width, size.height)))-\(name).jpg"
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().image.jpegData(compressionQuality: 0.7)?
            .write(to: URL(fileURLWithPath: folder).appendingPathComponent(file))
    }

    private func button(_ name: String) -> XCUIElement { app.buttons[name].firstMatch }

    /// The first button whose name starts like this.
    private func button(startingWith start: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", start)).firstMatch
    }

    private func button(containing part: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch
    }

    private func tap(_ name: String, scroll: Bool = false, line: UInt = #line) {
        tap(button(name), name, scroll: scroll, line: line)
    }

    /// Scrolls down to the element first, when asked to.
    private func tap(_ element: XCUIElement, _ name: String, scroll: Bool = false, line: UInt = #line) {
        if scroll { reach(element) }
        guard element.waitForExistence(timeout: 5) else {
            picture("99-missing-\(line)")
            return XCTFail("There is no \(name)", line: line)
        }
        element.tap()
    }

    /// Pulls the page up in steps until the middle of the element is free, and back down if it wasn't there.
    /// - Parameter top: where a header ends that lies over the page.
    private func reach(_ element: XCUIElement, below top: CGFloat = 90) {
        let bar = app.tabBars.firstMatch
        let bottom = (bar.exists && bar.isHittable ? bar.frame.minY : app.frame.height) - 14
        func isFree() -> Bool {
            element.exists && element.isHittable && element.frame.midY < bottom && element.frame.midY > top
        }
        for (from, to) in [(0.55, 0.2), (0.3, 0.6)] {
            for _ in 0..<16 where !isFree() {
                // At the edge, where there is nothing that could take it for a tap.
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.985, dy: from)).press(forDuration: 0.05,
                    thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.985, dy: to)), withVelocity: .default, thenHoldForDuration: 0.1)
            }
        }
    }

    /// Types into a field, in place of what is there.
    private func type(_ text: String, into label: String, line: UInt = #line) {
        let fields = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@ AND (elementType == %d OR elementType == %d OR elementType == %d)", label,
            XCUIElement.ElementType.textField.rawValue, XCUIElement.ElementType.textView.rawValue, XCUIElement.ElementType.secureTextField.rawValue))
        // A form behind the sheet can have a field with the same name.
        _ = fields.firstMatch.waitForExistence(timeout: 5)
        let field = (0..<fields.count).map { fields.element(boundBy: $0) }.last { $0.isHittable } ?? fields.firstMatch
        tap(field, "field \(label)", line: line)
        if let old = field.value as? String, !old.isEmpty, old != field.placeholderValue {
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count))
        }
        field.typeText(text)
    }

    private func text(_ part: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", part)).firstMatch
    }

    private func see(_ part: String, line: UInt = #line) {
        guard !text(part).waitForExistence(timeout: 5) else { return }
        picture("99-missing-\(line)")
        XCTFail("\(part) is not on the screen", line: line)
    }

    /// Taps a button of a question. A tap while the question is still coming up can get lost, so it is asked for again.
    private func answer(_ name: String, line: UInt = #line) {
        let choice = app.alerts.buttons[name].firstMatch
        guard choice.waitForExistence(timeout: 5) else { return XCTFail("There is no question with \(name)", line: line) }
        Thread.sleep(forTimeInterval: 0.5)
        choice.tap()
        if !app.alerts.firstMatch.waitForNonExistence(timeout: 2), choice.exists { choice.tap() }
    }

    private func back() { tap("Back") }

    /// Pulls the page away from the left edge, like in every other app.
    private func swipeBack() {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.4))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.4)))
        Thread.sleep(forTimeInterval: 1)
    }

    /// Taps the switch itself. A tap on the words next to it does nothing.
    private func flip(_ start: String, line: UInt = #line) {
        let row = app.switches.matching(NSPredicate(format: "label BEGINSWITH %@", start)).firstMatch
        for _ in 0..<12 where !(row.exists && row.isHittable && row.frame.maxY < app.frame.height - 60) { app.swipeUp(velocity: .slow) }
        guard row.exists else { return XCTFail("There is no switch \(start)", line: line) }
        row.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5)).withOffset(CGVector(dx: -26, dy: 0)).tap()
    }

    private func scrollDown(to part: String) {
        for _ in 0..<12 where !(text(part).exists && text(part).isHittable) { app.swipeUp(velocity: .slow) }
    }

    private var width: Int { Int(min(app.frame.width, app.frame.height)) }

    /// A button of the page or sheet that lies on top.
    private func tapTop(_ name: String, line: UInt = #line) {
        let all = app.buttons.matching(NSPredicate(format: "label == %@", name))
        guard all.firstMatch.waitForExistence(timeout: 5) else { return tap(all.firstMatch, name, line: line) }
        tap((0..<all.count).map { all.element(boundBy: $0) }.last { $0.isHittable } ?? all.firstMatch, name, line: line)
    }

    private func entry(_ part: String) -> XCUIElement { button(containing: part) }

    // MARK: - Data

    /// The folder of the app on this simulator.
    private func dataFolder() throws -> URL {
        let apps = URL(fileURLWithPath: NSHomeDirectory()).deletingLastPathComponent()
        let folders = try FileManager.default.contentsOfDirectory(at: apps, includingPropertiesForKeys: nil)
            .map { $0.appendingPathComponent("Documents/Journal") }
        return try XCTUnwrap(folders.first { FileManager.default.fileExists(atPath: $0.appendingPathComponent("journal.json").path) }, "The app has saved nothing")
    }

    /// Fourteen months of entries and habits, so that the calendar and the charts have something to show.
    private func writeHistory() throws {
        app.terminate()
        let folder = try dataFolder()
        let file = folder.appendingPathComponent("journal.json")
        var data = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        data["notebooks"] = [
            ["id": "home", "name": "Personal", "color": 0xFF3F7D6B as Int64, "sortOrder": 0],
            ["id": "travel", "name": "Travel", "color": 0xFFB3563E as Int64, "sortOrder": 1],
            ["id": "work", "name": "Work notes and long meetings", "color": 0xFF4A6FA5 as Int64, "sortOrder": 2],
        ]
        for (name, sky, ground) in [("lake.jpg", UIColor.systemTeal, UIColor.systemGreen), ("dunes.jpg", .systemOrange, .brown), ("night.jpg", .systemIndigo, .black)] {
            try Self.photo(sky, ground).write(to: folder.appendingPathComponent("media/" + name))
        }
        func attachment(_ name: String) -> [String: Any] { ["id": name, "entryId": "", "kind": 0, "fileName": name, "mime": "image/jpeg"] }

        let texts = [
            ("A quiet morning walk", "The pines smelled sharp after the rain, and the trail was **completely** still.\n\nWriting a few lines before coffee keeps the whole day grounded.", ["outside", "morning"], ["Anna"]),
            ("", "Called mom. She has planted *six* tomato plants on the balcony and wants to know why I never answer in the evening.", ["family"], ["Mom"]),
            ("Things to remember", "## This week\n\n- [x] Fix the bike\n- [ ] Write to Jonas\n- [ ] Book the train\n\n> Slow is smooth, smooth is fast.\n\n1. Breathe\n2. Go on", ["plans"], ["Jonas", "Anna"]),
            ("Late again", "Too much work, too little sleep. Going to bed now.", ["work", "sleep"], []),
        ]
        var entries: [[String: Any]] = []
        func add(_ ago: Int, _ hour: Int, _ which: Int, _ mood: Int, _ more: [String: Any] = [:]) {
            let text = texts[which % texts.count]
            var row: [String: Any] = [
                "id": "e\(entries.count)", "journalId": ["home", "home", "travel", "work"][which % 4], "title": text.0, "body": text.1,
                "createdAt": Self.millis(ago, hour), "zoneId": TimeZone.current.identifier, "mood": mood, "tags": text.2, "people": text.3,
            ]
            row.merge(more) { $1 }
            entries.append(row)
        }
        for ago in 1..<420 where ago % 3 != 0 || ago < 12 {
            add(ago, [7, 13, 21, 23][ago % 4], ago, 1 + (ago * 7 / 5 + ago / 30) % 5)
        }
        add(2, 18, 0, 5, [
            "title": "At the lake", "starred": true, "placeName": "Lake Tahoe, California", "weather": "Partly cloudy, 72°F",
            "attachments": [attachment("lake.jpg"), attachment("dunes.jpg"), attachment("night.jpg")],
        ])
        add(5, 9, 1, 4, ["title": "Dunes", "attachments": [attachment("dunes.jpg")]])
        let lastYear = Calendar.current.date(byAdding: .year, value: -1, to: Date()) ?? Date()
        add(0, 12, 0, 4, ["title": "One year ago", "createdAt": Int64(lastYear.timeIntervalSince1970 * 1000)])
        add(4, 9, 3, 2, ["title": "Thrown away", "deletedAt": Self.millis(1, 9)])
        data["entries"] = entries

        data["habits"] = [
            ["id": "walk", "name": "Go for a walk", "icon": "🚶", "color": 0xFF2E7D32 as Int64, "type": 0, "sortOrder": 0, "reminderTime": "07:30"],
            ["id": "water", "name": "Drink water", "icon": "💧", "color": 0xFF1565C0 as Int64, "type": 1, "targetValue": 8, "unit": "glasses", "sortOrder": 1],
            ["id": "write", "name": "Write every single day of the week", "icon": "✍️", "color": 0xFF6A1B9A as Int64, "type": 1, "targetValue": 200, "unit": "words", "journalLinked": true, "sortOrder": 2],
            ["id": "gym", "name": "Gym", "icon": "🏋️", "color": 0xFFC62828 as Int64, "type": 0, "frequencyType": 1, "daysOfWeek": 21, "sortOrder": 3],
            ["id": "old", "name": "Learn the flute", "icon": "🎵", "color": 0xFFEF6C00 as Int64, "type": 0, "archived": true, "sortOrder": 4],
        ]
        var records: [[String: Any]] = []
        let today = Self.epochDay(0)
        for ago in 0..<120 {
            if ago % 7 != 5 { records.append(["habitId": "walk", "dayEpoch": today - ago, "value": 1, "completed": true]) }
            let glasses = 3 + ago * 5 % 7
            records.append(["habitId": "water", "dayEpoch": today - ago, "value": glasses, "completed": glasses >= 8, "notes": ago == 3 ? "It was hot" : ""])
        }
        data["habitRecords"] = records
        try JSONSerialization.data(withJSONObject: data).write(to: file)
        app.launch()
    }

    private static func millis(_ ago: Int, _ hour: Int) -> Int64 {
        let day = Calendar.current.date(byAdding: .day, value: -ago, to: Date()) ?? Date()
        return Int64((Calendar.current.date(bySettingHour: hour, minute: 10, second: 0, of: day) ?? day).timeIntervalSince1970 * 1000)
    }

    private static func epochDay(_ ago: Int) -> Int {
        let now = Date()
        return Int(((now.timeIntervalSince1970 + Double(TimeZone.current.secondsFromGMT(for: now))) / 86_400).rounded(.down)) - ago
    }

    private static func photo(_ sky: UIColor, _ ground: UIColor) -> Data {
        let size = CGSize(width: 1200, height: 900)
        return UIGraphicsImageRenderer(size: size).jpegData(withCompressionQuality: 0.8) { context in
            sky.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIColor.white.withAlphaComponent(0.85).setFill()
            context.cgContext.fillEllipse(in: CGRect(x: 820, y: 120, width: 170, height: 170))
            ground.setFill()
            context.cgContext.fillEllipse(in: CGRect(x: -300, y: 520, width: 1100, height: 900))
            context.cgContext.fillEllipse(in: CGRect(x: 400, y: 600, width: 1300, height: 900))
        }
    }

    // MARK: - Tests

    func testA_FirstEntry() {
        see("Your journal is empty")
        picture("01-first-start", after: 1.5)
        tap("Calendar")
        picture("02-calendar-empty")
        tap("Habits")
        see("No habits yet")
        picture("03-habits-empty")
        tap("Insights")
        see("Nothing to show yet")
        app.tabBars.buttons["Journal"].tap()

        // Leaving an empty editor leaves nothing behind.
        tap("Write")
        XCTAssertTrue(app.textViews["Text of the entry"].waitForExistence(timeout: 5))
        picture("04-editor-empty", after: 1)
        tap("Back")
        see("Your journal is empty")

        tap("Write")
        type("A first day", into: "Title")
        type("This is the first line.", into: "Text of the entry")
        app.typeText("\n")
        tap("Bold")
        app.typeText("strong")
        picture("05-editor", after: 1)
        for line in 1...14 { app.typeText("\nLine \(line) of a long entry") }
        picture("06-editor-long", after: 1)
        tap("Mood")
        see("How are you feeling?")
        picture("07-mood", after: 1)
        // Choosing one closes the sheet.
        tap("Good")
        Thread.sleep(forTimeInterval: 1.5)
        tap("Tags")
        picture("08-tags", after: 1)
        app.typeTextIntoFocused("outside, Morning Walk", field: app.textFields.element(boundBy: app.textFields.count - 1))
        tapTop("Done")
        Thread.sleep(forTimeInterval: 1)
        tapTop("Done")
        see("A first day")
        see("#outside")
        picture("09-first-entry", after: 1)
        Thread.sleep(forTimeInterval: 1)
    }

    func testB_Editor() {
        // What was written is still there after the app was ended.
        tap(entry("A first day"), "the entry")
        see("Line 14 of a long entry")
        picture("10-entry", after: 1)
        tap("Edit")
        XCTAssertTrue(app.textViews["Text of the entry"].waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)

        tap("Add photos")
        let photos = app.images.matching(NSPredicate(format: "label BEGINSWITH 'Photo'"))
        if photos.firstMatch.waitForExistence(timeout: 15) {
            Thread.sleep(forTimeInterval: 1)
            photos.element(boundBy: 0).tap()
            photos.element(boundBy: 1).tap()
            picture("11-photo-picker")
            app.buttons["Add"].firstMatch.tap()
            XCTAssertTrue(button("Remove the photo").waitForExistence(timeout: 20), "The photos were not added")
        } else {
            picture("11-photo-picker")
            XCTFail("The photo picker shows nothing")
        }
        picture("12-photos", after: 2)
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label == 'Remove the photo'")).count, 2)
        tap("Remove the photo")
        Thread.sleep(forTimeInterval: 1)

        tap(button(startingWith: "Date, "), "the date")
        picture("13-date", after: 1)
        tapTop("Cancel")
        Thread.sleep(forTimeInterval: 1)
        tap(button(startingWith: "Time, "), "the time")
        picture("14-time", after: 1)
        tapTop("Cancel")
        Thread.sleep(forTimeInterval: 1)
        tap("People")
        app.typeTextIntoFocused("Anna", field: app.textFields.element(boundBy: app.textFields.count - 1))
        tapTop("Add")
        picture("15-people", after: 1)
        tapTop("Done")
        Thread.sleep(forTimeInterval: 1)
        tap("Add to favorites")
        tapTop("Done")
        see("Anna")
        picture("16-changed", after: 1)
        tap("More actions")
        picture("17-menu", after: 1)
        tap("Share as PDF")
        picture("18-pdf", after: 4)
        if button("Close").waitForExistence(timeout: 3) { tap("Close") } else { app.swipeDown(velocity: .fast) }
        Thread.sleep(forTimeInterval: 1.5)

        // A template and a prompt.
        swipeBack()
        tap("Write")
        Thread.sleep(forTimeInterval: 1)
        tap("Template")
        picture("19-templates", after: 1)
        tap(button(containing: "Gratitude"), "a template")
        picture("20-from-template", after: 1)
        tap("Prompt")
        picture("21-prompt", after: 1)
        tapTop("Write about this")
        Thread.sleep(forTimeInterval: 1)
        tap("More actions")
        tap("Delete entry")
        answer("Delete")
        Thread.sleep(forTimeInterval: 1.5)
    }

    func testC_Timeline() throws {
        try writeHistory()
        see("On this day")
        picture("30-timeline", after: 1.5)
        app.swipeUp()
        picture("31-timeline-2", after: 1)
        app.swipeDown()
        app.swipeDown()

        tap(entry("At the lake"), "the entry with photos", scroll: true)
        see("Lake Tahoe")
        picture("32-entry", after: 1.5)
        tap("Photo 1 of 3")
        picture("33-photo", after: 1.5)
        app.swipeLeft()
        picture("34-photo-2", after: 2)
        XCTAssertEqual(app.images["Photo 2 of 3"].firstMatch.frame.minX, 0, accuracy: 2, "The photo stopped halfway")
        tap("Close")
        Thread.sleep(forTimeInterval: 1)
        tap("#outside", scroll: true)
        XCTAssertTrue(app.navigationBars["#outside"].waitForExistence(timeout: 5), "The page of the tag did not open")
        picture("35-tag", after: 1)
        swipeBack()
        XCTAssertTrue(button("Edit").waitForExistence(timeout: 5), "The swipe did not go back to the entry")
        swipeBack()

        tap("Search")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        app.typeText("tomato")
        picture("36-search", after: 1)
        app.typeText(" zzz")
        see("Nothing found")
        picture("37-nothing-found")
        tap("Close the search")

        tap("Filter")
        picture("38-filter", after: 1)
        tap("Great")
        tap("Favorites")
        flip("From date")
        picture("39-filter-set", after: 1)
        flip("From date")
        tapTop("Done")
        Thread.sleep(forTimeInterval: 1)
        picture("40-filtered")
        tap("Clear filters")
        tap("Travel")
        picture("41-one-journal", after: 1)
        tap("All")

        // Several at once.
        let first = entry("Late again")
        tapHold(first)
        see("1 selected")
        entry("At the lake").tap()
        picture("42-selected")
        tap("Move to a journal")
        picture("43-move", after: 1)
        tap(app.sheets.buttons["Travel"].exists ? app.sheets.buttons["Travel"].firstMatch : button("Travel"), "the journal")
        Thread.sleep(forTimeInterval: 1)
        tapHold(entry("At the lake"))
        tap("Delete")
        answer("Delete")
        see("to trash")
        picture("44-undo", after: 0.5)
        tap("Undo")
        XCTAssertTrue(entry("At the lake").waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)
    }

    func testD_CalendarAndHabits() {
        tap("Calendar")
        picture("50-calendar", after: 1)
        tap("Previous month")
        picture("51-last-month")
        tap("Today")
        app.swipeUp()
        picture("52-day", after: 1)
        tap("Check off Go for a walk")
        Thread.sleep(forTimeInterval: 1)

        tap("Habits")
        picture("53-habits", after: 1)
        tap("One more: Drink water")
        tap("Check off Go for a walk")
        picture("54-checked", after: 1)
        tap("Next week")
        XCTAssertFalse(button("Check off Go for a walk").isEnabled, "A day that hasn't come yet can be checked off")
        picture("55-next-week")
        tap("Today")
        tap(button(startingWith: "💧"), "the water habit")
        picture("56-habit", after: 1)
        app.swipeUp()
        picture("57-habit-2", after: 1)
        app.swipeUp()
        tap("Edit")
        picture("58-edit-habit", after: 1.5)
        type("abc", into: "Daily target")
        see("a number above 0")
        picture("59-wrong-target")
        tapTop("Cancel")
        Thread.sleep(forTimeInterval: 1)

        tap("New habit")
        type("Read", into: "Habit name")
        tap("Color 3")
        app.swipeUp()
        tap(button(startingWith: "Custom schedule"), "the schedule", scroll: true)
        tap("Specific days", scroll: true)
        tap("Sunday", scroll: true)
        picture("60-new-habit", after: 1)
        tapTop("Save")
        see("Read")
        Thread.sleep(forTimeInterval: 1)
        tap(button(startingWith: "Archived"), "the archive", scroll: true)
        picture("61-archived", after: 1)
        Thread.sleep(forTimeInterval: 1)
    }

    func testE_Insights() {
        tap("Insights")
        picture("65-insights", after: 1.5)
        tap("1 year")
        app.swipeUp()
        picture("66-insights-2", after: 1)
        app.swipeUp()
        picture("67-insights-3", after: 1)
        tap(button(startingWith: "#outside"), "the tag", scroll: true)
        see("At the lake")
        swipeBack()
        XCTAssertTrue(text("Most-used tags").waitForExistence(timeout: 5))
        app.swipeDown()
        app.swipeDown()
        app.swipeDown()
        tap("All time")
        picture("68-all-time", after: 1)
        XCUIDevice.shared.orientation = .landscapeLeft
        picture("69-landscape", after: 1.5)
    }

    func testF_Settings() {
        app.tabBars.buttons["More"].tap()
        picture("70-more", after: 1)
        tap(button(startingWith: "Journals"), "the journals")
        picture("71-journals", after: 1)
        tap("Edit Travel")
        picture("72-edit-journal", after: 1)
        type("Trips", into: "Journal name")
        tapTop("Save")
        see("Trips")
        entryRow("Work notes").swipeLeft()
        tapTop("Delete")
        see("Its entries are kept")
        picture("73-delete-journal")
        answer("Cancel")
        swipeBack()
        tap(button(startingWith: "People"), "the people")
        see("Jonas")
        picture("74-people", after: 1)
        swipeBack()
        tap(button(startingWith: "Tags"), "the tags")
        entryRow("#sleep").swipeLeft()
        tapTop("Rename")
        XCTAssertTrue(app.alerts.textFields.firstMatch.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.5)
        app.alerts.textFields.firstMatch.typeText("ing")
        picture("75-rename-tag")
        answer("Save")
        see("#sleeping")
        swipeBack()
        tap(button(startingWith: "Templates"), "the templates")
        tap("New template")
        type("Dream", into: "Template name")
        picture("76-new-template", after: 0.5)
        tapTop("Save")
        see("Dream")
        picture("77-templates", after: 1)
        swipeBack()

        tap(button(startingWith: "Reminders"), "the reminders")
        flip("Daily writing reminder")
        let question = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if question.waitForExistence(timeout: 5) {
            picture("78-may-it")
            question.buttons.element(boundBy: 0).tap()
        }
        XCTAssertTrue(button("Open Settings").waitForExistence(timeout: 8), "Nothing says that the reminders can't appear")
        picture("79-reminders", after: 1)
        flip("Daily writing reminder")
        swipeBack()

        tap(button(startingWith: "Import & export"), "the export", scroll: true)
        picture("80-data", after: 1)
        tap(button(startingWith: "PDF"), "the book")
        XCTAssertTrue(button("Close").waitForExistence(timeout: 60) || app.otherElements["ActivityListView"].exists)
        picture("81-book", after: 2)
        if button("Close").exists { tap("Close") } else { app.swipeDown(velocity: .fast) }
        Thread.sleep(forTimeInterval: 1.5)
        swipeBack()

        tap(button(startingWith: "Trash"), "the trash", scroll: true)
        see("Thrown away")
        picture("82-trash", after: 1)
        tap(button(startingWith: "Thrown away"), "the entry in the trash")
        picture("83-trashed-entry", after: 1)
        tap("Restore")
        Thread.sleep(forTimeInterval: 1)
        if button("Edit").exists || !text("Trash is empty").exists { swipeBack() }
        app.tabBars.buttons["More"].tap()
        Thread.sleep(forTimeInterval: 1)
        app.tabBars.buttons["More"].tap()
        Thread.sleep(forTimeInterval: 1)

        tap(button(startingWith: "Appearance"), "the appearance", scroll: true)
        picture("84-appearance", after: 1)
        app.swipeUp()
        picture("85-appearance-2", after: 1)
        swipeBack()
        tap(button(startingWith: "About"), "the last page", scroll: true)
        picture("86-about", after: 1)
        Thread.sleep(forTimeInterval: 1)
    }

    /// A backup to a server with a certificate that nobody vouches for, and back again.
    func testG_Server() throws {
        guard let server = ProcessInfo.processInfo.environment["SERVER"] else { throw XCTSkip("There is no server to try") }
        app.tabBars.buttons["More"].tap()
        tap(button(startingWith: "Backup"), "the backup")
        picture("100-backup", after: 1)
        type(server, into: "Server address")
        type("test", into: "Username")
        type("wrong", into: "Password")
        type("phone-\(width)/My Journal", into: "Folder on the server")
        tap("Test and save", scroll: true)
        XCTAssertTrue(app.alerts.buttons["Trust it"].waitForExistence(timeout: 15))
        picture("101-certificate")
        answer("Trust it")
        scrollUp(to: "password")
        picture("102-wrong-password", after: 1)
        type("test-only", into: "Password")
        tap("Test and save", scroll: true)
        XCTAssertTrue(app.alerts.buttons["Trust it"].waitForExistence(timeout: 15))
        answer("Trust it")
        scrollUp(to: "Connected")
        picture("103-connected", after: 0.5)

        // Encrypted, so that the way back needs the passphrase.
        flip("Encrypt the backups")
        // On the small phone it comes up half behind the tabs.
        reach(app.secureTextFields["Passphrase"].firstMatch)
        type("open sesame", into: "Passphrase")
        type("open sesame", into: "The same again")
        tap("Save the passphrase", scroll: true)
        XCTAssertTrue(button("Change the passphrase").waitForExistence(timeout: 5), "The passphrase was not saved")
        picture("104-encrypted", after: 0.5)
        for _ in 0..<4 { app.swipeDown() }
        tap("Back up now")
        XCTAssertTrue(text("Backup saved to").waitForExistence(timeout: 60))
        picture("105-backed-up", after: 0.5)
        tap("Show the backups", scroll: true)
        let backup = button(containing: "Encrypted")
        XCTAssertTrue(backup.waitForExistence(timeout: 20))
        tap(backup, "the backup", scroll: true)
        picture("106-bring-back", after: 1)
        tapTop("Replace everything")
        scrollUp(to: "Imported")
        picture("107-restored", after: 0.5)
        swipeBack()
        app.tabBars.buttons["Journal"].tap()
        XCTAssertTrue(entry("At the lake").waitForExistence(timeout: 5), "The entries did not come back")
        Thread.sleep(forTimeInterval: 1)
    }

    func testH_Lock() {
        app.tabBars.buttons["More"].tap()
        tap(button(startingWith: "App lock"), "the lock", scroll: true)
        picture("110-lock", after: 1)
        tap("Journal PIN")
        type("1234", into: "New PIN")
        type("1235", into: "New PIN again")
        tapTop("Save")
        see("not the same")
        picture("111-new-pin")
        type("1234", into: "New PIN again")
        tapTop("Save")
        XCTAssertTrue(button("Change PIN").waitForExistence(timeout: 5))
        picture("112-pin-set", after: 1)

        app.terminate()
        app.launch()
        see("Journal is locked")
        picture("113-locked", after: 1.5)
        type("9999", into: "PIN")
        tap("Unlock")
        see("Wrong PIN")
        picture("114-wrong-pin")
        type("1234", into: "PIN")
        tap("Unlock")
        XCTAssertTrue(text("Journal is locked").waitForNonExistence(timeout: 8), "The right PIN does not open it")
        picture("115-open", after: 1)

        // The PIN is needed to take the lock off.
        app.tabBars.buttons["More"].tap()
        tap(button(startingWith: "App lock"), "the lock", scroll: true)
        tap("Off")
        type("4321", into: "Current PIN")
        tapTop("OK")
        see("Wrong PIN")
        type("1234", into: "Current PIN")
        tapTop("OK")
        XCTAssertTrue(button("Change PIN").waitForNonExistence(timeout: 5))
        picture("116-off", after: 1)
        Thread.sleep(forTimeInterval: 1)
    }

    func testI_LargeLetters() {
        app.terminate()
        app.launchArguments = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]
        app.launch()
        picture("120-timeline-large", after: 1.5)
        reach(entry("At the lake"), below: 300)
        tap(entry("At the lake"), "an entry")
        picture("121-entry-large", after: 1)
        tap("Edit")
        picture("122-editor-large", after: 1.5)
        tap("Back")
        Thread.sleep(forTimeInterval: 1)
        tap("Calendar")
        picture("123-calendar-large", after: 1)
        tap("Habits")
        picture("124-habits-large", after: 1)
        tap("Insights")
        picture("125-insights-large", after: 1)
        app.tabBars.buttons["More"].tap()
        picture("126-more-large", after: 1)
    }

    /// Runs on its own, with the simulators in dark mode.
    func testZ_Dark() {
        picture("90-timeline-dark", after: 1.5)
        tap(entry("At the lake"), "an entry", scroll: true)
        picture("91-entry-dark", after: 1)
        tap("Edit")
        picture("92-editor-dark", after: 1.5)
        tap("Back")
        Thread.sleep(forTimeInterval: 1)
        tap("Calendar")
        picture("93-calendar-dark", after: 1)
        tap("Habits")
        picture("94-habits-dark", after: 1)
        tap("Insights")
        picture("95-insights-dark", after: 1)
        app.tabBars.buttons["More"].tap()
        picture("96-more-dark", after: 1)
        tap(button(startingWith: "Backup"), "the backup")
        picture("97-backup-dark", after: 1)
    }

    // MARK: - More helpers

    private func tapHold(_ element: XCUIElement, line: UInt = #line) {
        guard element.waitForExistence(timeout: 5) else { return tap(element, "element to hold", line: line) }
        element.press(forDuration: 1)
    }

    /// A row of a list, by a part of its text.
    private func entryRow(_ part: String) -> XCUIElement {
        app.cells.containing(NSPredicate(format: "label CONTAINS %@", part)).firstMatch
    }

    private func scrollUp(to part: String, line: UInt = #line) {
        for _ in 0..<8 where !(text(part).exists && text(part).isHittable) { app.swipeDown(velocity: .slow) }
        see(part, line: line)
    }
}

private extension XCUIApplication {
    /// The sheets with one field.
    func typeTextIntoFocused(_ text: String, field: XCUIElement) {
        field.tap()
        field.typeText(text)
    }
}
