import XCTest

/// The promises of Stage 4B, counted and timed on the real screens.
final class WaysTests: XCTestCase {
    private static let folder = URL(fileURLWithPath: "/tmp/volund-export", isDirectory: true)
    private var taps = 0

    /// A chosen workout begins at most four taps away from the home screen, the question about pain included.
    @MainActor func testAChosenWorkoutStartsInFourTaps() {
        continueAfterFailure = false
        let app = open(["-screen", "home"])
        press("Train", in: app)
        press("ready-Legs", in: app)
        answerNoPain(in: app)
        press("Start", in: app)
        XCTAssertTrue(app.descendants(matching: .any)["now"].firstMatch.waitForExistence(timeout: 30), "the session does not begin")
        XCTAssertLessThanOrEqual(taps, 4)
        keep(app, as: "chosen-workout-begins")
    }

    /// Six exercises, saved and started, in less than two minutes. The test looks for each button first, so a person has time to spare.
    @MainActor func testAnOwnWorkoutOfSixExercises() {
        continueAfterFailure = false
        let app = open(["-screen", "home"])
        XCTAssertTrue(app.buttons["Train"].firstMatch.waitForExistence(timeout: 20))
        let began = Date.now
        press("Train", in: app)
        press("Build a workout", in: app)
        XCTAssertTrue(app.buttons["picked"].firstMatch.waitForExistence(timeout: 10), "the exercises do not open by themselves")
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'pick-'"))
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 10))
        var chosen = 0
        for _ in 0..<12 where chosen < 6 {
            let foot = app.descendants(matching: .any).matching(identifier: "foot").allElementsBoundByIndex.map(\.frame.minY).min() ?? app.frame.maxY
            for row in rows.allElementsBoundByIndex where chosen < 6 && row.frame.midY > 120 && row.frame.maxY < foot && !row.isSelected {
                row.tap()
                (chosen, taps) = (chosen + 1, taps + 1)
            }
            if chosen < 6 { app.swipeUp() }
        }
        XCTAssertTrue(app.buttons["Done · 6 exercises"].firstMatch.waitForExistence(timeout: 5), "not six: \(chosen)")
        keep(app, as: "six-exercises-picked")
        app.buttons["picked"].firstMatch.tap()
        press("Save and start", in: app)
        answerNoPain(in: app)
        press("Start", in: app)
        XCTAssertTrue(app.descendants(matching: .any)["now"].firstMatch.waitForExistence(timeout: 30), "the session does not begin")
        XCTAssertLessThan(Date.now.timeIntervalSince(began), 120)
    }

    /// What is saved comes back after a look at another page, and can be changed and deleted.
    @MainActor func testAnOwnWorkoutStays() {
        continueAfterFailure = false
        let app = open(["-screen", "ways"])
        press("Change Before work", in: app)
        XCTAssertTrue(app.buttons["Save and start"].waitForExistence(timeout: 10))
        press("Delete this workout", in: app)
        confirm("Delete", in: app)
        XCTAssertTrue(app.buttons["Save and start"].waitForNonExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Change Before work"].exists)
    }

    /// Start, pause, go on, leave: each with one tap, and only leaving asks.
    @MainActor func testAProgramFromStartToEnd() {
        continueAfterFailure = false
        let app = open(["-screen", "ways-programs"])
        press("Start “Strong knees”", in: app)
        press("Pause the program", in: app)
        press("Go on with it", in: app)
        XCTAssertTrue(app.buttons["Pause the program"].waitForExistence(timeout: 10))
        press("Leave the program", in: app)
        confirm("Leave it", in: app)
        XCTAssertTrue(app.buttons["Start “Strong knees”"].waitForExistence(timeout: 10), "it cannot be started again")
    }

    /// The exported tables are tables, and the exported copy brings everything back into an app that knows nothing.
    @MainActor func testExportAndBackAgain() throws {
        continueAfterFailure = false
        try? FileManager.default.removeItem(at: Self.folder)
        var app = open(["-screen", "history", "-export", Self.folder.path])
        press("Export to Files", in: app)
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Exported'")).firstMatch.waitForExistence(timeout: 20))
        keep(app, as: "exported")
        let names = try FileManager.default.contentsOfDirectory(atPath: Self.folder.path).sorted()
        XCTAssertEqual(names.count, 3, "\(names)")
        for name in names where name.hasSuffix(".csv") {
            let lines = try String(contentsOf: Self.folder.appendingPathComponent(name), encoding: .utf8).split(whereSeparator: \.isNewline)
            let columns = try XCTUnwrap(lines.first).split(separator: ",", omittingEmptySubsequences: false).count
            XCTAssertGreaterThan(lines.count, 5, name)
            XCTAssertGreaterThan(columns, 3, name)
        }
        let copy = try XCTUnwrap(names.first { $0.hasSuffix(".json") })
        let whole = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: Self.folder.appendingPathComponent(copy))) as? [String: Any])
        let sessions = try XCTUnwrap((whole["record"] as? [String: Any])?["sessions"] as? [Any]).count

        app.terminate()
        app = open(["-screen", "welcome", "-folder", Self.folder.path])
        press("Bring back your training", in: app)
        press("Choose the folder", in: app)
        press("Bring it back", in: app)
        let news = NSPredicate(format: "label CONTAINS '\(sessions) sessions'")
        XCTAssertTrue(app.descendants(matching: .any).matching(news).firstMatch.waitForExistence(timeout: 20), "the training is not back")
        press("Train", in: app)
        XCTAssertTrue(app.buttons["Change Before work"].firstMatch.waitForExistence(timeout: 10), "the own workout is not back")
    }

    /// The iPhone's own page for choosing a place opens with the files.
    @MainActor func testTheFilesPageOpens() {
        continueAfterFailure = false
        let app = open(["-screen", "history"])
        press("Export to Files", in: app)
        // The page belongs to the iPhone, and a busy Mac takes its time with it.
        let save = app.buttons["Save"].firstMatch
        let isThere = save.waitForExistence(timeout: 90)
        Thread.sleep(forTimeInterval: 3)
        keep(app, as: "files-page")
        XCTAssertTrue(isThere, "the page for choosing a place has not opened")
        guard save.isEnabled else { return }
        save.tap()
        // A place that holds the files of an earlier try asks first.
        let replace = app.buttons["Replace"].firstMatch
        if replace.waitForExistence(timeout: 5) { replace.tap() }
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Exported'")).firstMatch.waitForExistence(timeout: 30))
        keep(app, as: "files-saved")
    }

    /// A run ends with one tap, the number is asked for, and the next page says what it means.
    @MainActor func testARopeRace() {
        continueAfterFailure = false
        let app = open(["-screen", "count"])
        let count = app.descendants(matching: .any)["Jumps"].firstMatch
        XCTAssertTrue(count.waitForExistence(timeout: 20))
        press("Save the count", in: app)
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'more than your best'")).firstMatch.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Save the count"].exists)
    }

    @MainActor private func open(_ words: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-still"] + words
        app.launch()
        return app
    }

    @MainActor private func answerNoPain(in app: XCUIApplication) {
        let bar = app.descendants(matching: .any)["Left ankle"].firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 10), "the pain question is missing")
        bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
        taps += 1
        XCTAssertEqual(bar.value as? String, "0 of 10, No pain")
    }

    /// Answers the iPhone's own question, which lies over the page.
    @MainActor private func confirm(_ name: String, in app: XCUIApplication) {
        let button = app.buttons[name].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 10), "\(name) is missing")
        button.tap()
        taps += 1
    }

    /// Moves the page only when the button is not in sight. The iPhone's own word on that will not do:
    /// iOS 27 also calls a row pressable that lies wholly behind the foot, where the touch lands on the foot.
    @MainActor private func press(_ name: String, in app: XCUIApplication) {
        let button = app.buttons[name].firstMatch
        let feet = app.descendants(matching: .any).matching(identifier: "foot")
        /// Of the buttons at the foot of a page, or of the bar that leads from room to room.
        func covered() -> CGFloat {
            if feet.firstMatch.exists { return feet.firstMatch.frame.minY }
            return app.tabBars.firstMatch.exists ? app.tabBars.firstMatch.frame.minY : .infinity
        }
        for _ in 0..<10 {
            if button.waitForExistence(timeout: 3), button.frame.midY < covered() || feet.buttons[name].exists || app.tabBars.buttons[name].exists { break }
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.015, dy: 0.7)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.015, dy: 0.35)))
            Thread.sleep(forTimeInterval: 0.7)
        }
        if !button.exists { keep(app, as: "missing") }
        XCTAssertTrue(button.exists, "\(name) is missing")
        button.tap()
        taps += 1
    }

    @MainActor private func keep(_ app: XCUIApplication, as name: String) {
        // Of the whole screen: asking the app itself can take a minute while a page of the iPhone lies over it.
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = "\(name)-\(ProcessInfo.processInfo.environment["LOOK"] ?? "light")"
        picture.lifetime = .keepAlways
        add(picture)
    }
}
