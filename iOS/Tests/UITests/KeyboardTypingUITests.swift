import XCTest

/// Typing on the real Control-V keyboard in the simulator: suggestions,
/// corrections on a space and swipe typing, checked by what ends up in the
/// field. Needs the keyboard added (SetupFlowUITests/test_settings_addKeyboard).
///
///     xcodebuild test … -only-testing:'Control-V UITests/KeyboardTypingUITests'
final class KeyboardTypingUITests: XCTestCase {
    private let app = XCUIApplication()
    private var field: XCUIElement { app.textViews["translate.editor"] }
    /// Key centres by lowercase letter, read once from the keys on screen.
    private var keys: [Character: CGPoint] = [:]

    override func setUp() {
        continueAfterFailure = false
        app.launchArguments = ["-ui.tab", "translate", "-ui.setupState", "both", "-ui.licenseState", "trial"]
        app.launch()
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        switchToControlVKeyboard()
        clearField()
        readKeys()
    }

    override func tearDown() {
        save("end-\(name.split(separator: " ").last?.replacingOccurrences(of: "]", with: "") ?? "test")")
    }

    // MARK: - Tests

    func test_typing_correctsOnSpace_andOffersCompletions() {
        type("teh")
        save("typing-teh")
        tapSpace()
        XCTAssertEqual(text, "The ", "a space fixes the typo and keeps the sentence capital")
        type("tomor")
        usleep(600_000)
        save("typing-tomor")
        let tomorrow = app.buttons.matching(NSPredicate(format: "label == 'tomorrow'")).firstMatch
        XCTAssertTrue(tomorrow.waitForExistence(timeout: 3), "the bar offers the completion")
        tomorrow.tap()
        XCTAssertEqual(text, "The tomorrow ")
    }

    func test_typing_backspaceAfterACorrection_putsTheWordBack() {
        type("teh")
        tapSpace()
        XCTAssertEqual(text, "The ")
        tapKey(label: "Backspace")
        XCTAssertEqual(text, "Teh ", "one backspace undoes the correction")
        type("teh")
        tapSpace()
        XCTAssertEqual(text, "Teh teh ", "and the word is left alone for the rest of the session")
    }

    func test_swipe_writesWords_withSpacesBetween() throws {
        // A picture of the trail, taken while the finger is still down.
        DispatchQueue.global().asyncAfter(deadline: .now() + 1.6) { [self] in save("swipe-trail") }
        try swipe("hello")
        usleep(500_000)
        save("swipe-hello")
        XCTAssertEqual(text, "Hello")
        try swipe("world")
        XCTAssertEqual(text, "Hello world", "the second swipe brings its own space")
        tapKey(label: "Backspace")
        XCTAssertEqual(text, "Hello ", "a backspace takes the swiped word back whole")
        type("you")
        XCTAssertEqual(text, "Hello you")
    }

    func test_swipe_followsTheSentenceLanguage() throws {
        try swipe("gracias")
        XCTAssertEqual(text, "Gracias", "a Spanish word on the English keyboard")
        try swipe("por")
        try swipe("todo")
        XCTAssertEqual(text, "Gracias por todo")
        tapSpace()
        type("tambien")
        tapSpace()
        XCTAssertEqual(text, "Gracias por todo también ", "the sentence is Spanish, so are the corrections")
    }

    /// What the system keyboard does without being asked: offers a first
    /// word, ends a sentence on a double space, capitalises the next one.
    func test_typing_keepsTheSystemKeyboardsHabits() {
        let first = app.buttons.matching(NSPredicate(format: "label == %@", "I'm")).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 5), "an empty field offers a first word")
        save("typing-predictions")
        first.tap()
        XCTAssertEqual(text, "I'm ")
        type("here")
        tapSpace()
        tapSpace()
        XCTAssertEqual(text, "I'm here. ", "two spaces end the sentence")
        type("ok")
        XCTAssertEqual(text, "I'm here. Ok", "and the next word starts with a capital")
        tapKey(label: "Backspace")
        tapKey(label: "Backspace")
        type("dont")
        tapSpace()
        XCTAssertEqual(text, "I'm here. Don't ", "the apostrophe comes back, the capital stays")
    }

    /// The keyboard's own language (long press on V): Spanish brings ñ, and
    /// a real word gives way to its far commoner twin ("ano" → "año").
    func test_language_spanishLayout_bringsEnye() throws {
        selectKeyboardLanguage("Español")
        defer { selectKeyboardLanguage("English") }
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label == 'ñ' OR label == 'Ñ'")).firstMatch.waitForExistence(timeout: 5), "ñ key")
        save("language-spanish")
        readKeys(rows: ["qwertyuiop", "asdfghjklñ", "zxcvbnm"])
        try swipe("mañana")
        XCTAssertEqual(text, "Mañana")
        tapSpace()
        type("ano")
        tapSpace()
        XCTAssertEqual(text, "Mañana año ")
    }

    /// Holding V opens its options; lifting the finger must leave them
    /// there, not translate (it used to: the lift counted as a tap).
    func test_holdingV_opensOptions_withoutTranslating() {
        type("hola")
        let translate = app.descendants(matching: .any)["Translate and replace"].firstMatch
        translate.press(forDuration: 0.9)
        sleep(1)
        save("options-after-hold")
        XCTAssertTrue(app.descendants(matching: .any)["keyboard.language"].firstMatch.waitForExistence(timeout: 3), "options stay after the finger lifts")
        XCTAssertEqual(text, "Hola", "nothing was translated")
        translate.press(forDuration: 0.9)
    }

    private func selectKeyboardLanguage(_ name: String) {
        let translate = app.descendants(matching: .any)["Translate and replace"].firstMatch
        XCTAssertTrue(translate.waitForExistence(timeout: 5))
        translate.press(forDuration: 0.9)
        let chip = app.descendants(matching: .any)["keyboard.language"].firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 5), "keyboard language chip in the options band")
        chip.tap()
        let option = app.buttons.matching(NSPredicate(format: "label ENDSWITH %@", name)).firstMatch
        XCTAssertTrue(option.waitForExistence(timeout: 5), "Keyboard: \(name)")
        option.tap()
        sleep(1)
        // Close the options band if the choice left it open.
        if chip.exists { translate.press(forDuration: 0.9) }
        usleep(500_000)
    }

    // MARK: - Typing

    private var text: String { (field.value as? String) ?? "" }

    private func type(_ word: String) {
        for letter in word { tap(keys[letter]!) }
        usleep(150_000)
    }

    private func tapSpace() {
        tapKey(label: "space")
        usleep(250_000)
    }

    private func tapKey(label: String) {
        let key = app.descendants(matching: .any).matching(NSPredicate(format: "label ==[c] %@", label)).firstMatch
        XCTAssertTrue(key.waitForExistence(timeout: 3), "\(label) key")
        key.tap()
        usleep(150_000)
    }

    private func tap(_ point: CGPoint) {
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: point.x, dy: point.y)).tap()
    }

    /// One finger through the centres of the word's letters, a few points per
    /// key so the path is a line and not a jump.
    private func swipe(_ word: String) throws {
        let centres = word.map { keys[$0]! }
        var points: [NSValue] = []
        for (from, to) in zip(centres, centres.dropFirst()) {
            let steps = max(Int(hypot(to.x - from.x, to.y - from.y) / 8), 1)
            for step in 0..<steps {
                let t = CGFloat(step) / CGFloat(steps)
                points.append(NSValue(cgPoint: CGPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t)))
            }
        }
        points.append(NSValue(cgPoint: centres[centres.count - 1]))
        try CVTouchPath.dragThrough(points, duration: 0.05 * Double(points.count))
        usleep(400_000)
    }

    // MARK: - Setup

    /// The corner keys of each row give every key's centre: rows are evenly spaced.
    private func readKeys(rows: [String] = ["qwertyuiop", "asdfghjkl", "zxcvbnm"]) {
        for row in rows {
            guard let first = row.first, let last = row.last else { continue }
            let from = frame(of: first), to = frame(of: last)
            for (index, letter) in row.enumerated() {
                let t = CGFloat(index) / CGFloat(row.count - 1)
                keys[letter] = CGPoint(x: from.midX + (to.midX - from.midX) * t, y: from.midY)
            }
        }
    }

    private func frame(of letter: Character) -> CGRect {
        let key = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@ OR label == %@", String(letter), String(letter).uppercased())).firstMatch
        XCTAssertTrue(key.waitForExistence(timeout: 5), "\(letter) key")
        return key.frame
    }

    private func clearField() {
        guard !text.isEmpty else { return }
        field.press(forDuration: 1.0)
        let selectAll = app.menuItems["Select All"]
        if selectAll.waitForExistence(timeout: 3) { selectAll.tap() }
        tapKey(label: "Backspace")
    }

    private func switchToControlVKeyboard() {
        if app.descendants(matching: .any)["Translate and replace"].waitForExistence(timeout: 3) { return }
        let globe = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS[c] 'next keyboard' OR label CONTAINS[c] 'keyboard switcher' OR identifier == 'Next keyboard'")).firstMatch
        if globe.waitForExistence(timeout: 3) {
            globe.press(forDuration: 1.2)
        } else {
            app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 46, dy: app.frame.height - 45)).press(forDuration: 1.2)
        }
        let item = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Control-V'")).firstMatch
        if item.waitForExistence(timeout: 3) { item.tap() }
        XCTAssertTrue(app.descendants(matching: .any)["Translate and replace"].waitForExistence(timeout: 5), "Control-V keyboard is up")
    }

    private func save(_ name: String) {
        let directory = ProcessInfo.processInfo.environment["SNAPSHOT_DIR"] ?? "/tmp/controlv-uitests"
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: directory).appendingPathComponent("\(name).png"))
    }
}
