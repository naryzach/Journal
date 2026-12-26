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
        if let folder = ProcessInfo.processInfo.environment["SCREENS"], !isReporting {
            isReporting = true
            defer { isReporting = false }
            let width = Int(min(app.frame.width, app.frame.height))
            let line = issue.sourceCodeContext.location?.lineNumber ?? 0
            let report = "\(name) on \(width), line \(line): \(issue.compactDescription)\n\(app.debugDescription)\n"
            try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
            try? Data(report.utf8).write(to: URL(fileURLWithPath: folder).appendingPathComponent("problem-\(width)-\(name.suffix(14).filter(\.isLetter))-\(line).txt"))
        }
        // SwiftUI says this about its own bar above the keyboard, which has no size yet when it comes up.
        if issue.compactDescription.contains("Invalid frame dimension"), app.keyboards.count > 0 || issue.sourceCodeContext.location == nil { return }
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
        if scroll {
            for _ in 0..<12 where !(element.exists && element.isHittable) { app.swipeUp(velocity: .slow) }
            // Half under the tab bar it counts as reachable, but the tap would go to the bar.
            if element.exists, element.frame.maxY > app.frame.height - 110 { app.swipeUp(velocity: .slow) }
        }
        guard element.waitForExistence(timeout: 5) else {
            picture("99-missing-\(line)")
            return XCTFail("There is no \(name)", line: line)
        }
        element.tap()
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

    // MARK: - Tests

    func testA_FirstStart() {
        see("Your journal is empty")
        picture("01-first-start", after: 1.5)
    }

    func testZ_Dark() {
        picture("90-dark", after: 1.5)
    }
}
