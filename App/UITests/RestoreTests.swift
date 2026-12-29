import XCTest

/// Training outlives the app. The first half trains and lets the app write its copy into a folder. Then app.yml deletes the app, and
/// the second half installs it anew and brings the copy back. The folder lies outside the app, as one in iCloud Drive would.
final class RestoreTests: XCTestCase {
    private static let folder = URL(fileURLWithPath: "/tmp/volund-copies", isDirectory: true)
    private static let before = folder.appendingPathComponent("before.txt")

    @MainActor func testBeforeTheAppIsDeleted() throws {
        continueAfterFailure = false
        addTeardownBlock { await Self.photograph("restore-before") }
        try? FileManager.default.removeItem(at: Self.folder)
        try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        let app = open()
        for name in ["Begin", "I have read this", "Bounce", "Continue", "Some training", "Continue", "Left ankle", "Rebuild", "Save"] { press(name, in: app) }
        Thread.sleep(forTimeInterval: 1.5)
        press("Continue", in: app)
        // The days, as they are offered.
        XCTAssertTrue(app.buttons["Monday"].waitForExistence(timeout: 10))
        press("Continue", in: app)
        XCTAssertTrue(app.descendants(matching: .any)["Remind me"].firstMatch.waitForExistence(timeout: 10))
        press("Continue", in: app)
        allowReminders()
        for name in ["Two dumbbells", "Continue", "Later", "Begin training"] { press(name, in: app) }

        press("train", in: app)
        answerNoPain(in: app)
        press("Time and energy", in: app)
        press("7 minutes", in: app)
        press("Start", in: app)
        XCTAssertTrue(app.staticTexts["Forged"].waitForExistence(timeout: 180), "the session does not reach its end by itself")
        press("Continue", in: app)
        // How it felt takes one tap, and counts at once.
        press("Good", in: app)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label == 'Good' AND selected == true")).firstMatch.waitForExistence(timeout: 10))
        answerNoPain(in: app)
        press("Save", in: app)
        press("Choose a folder", in: app)
        XCTAssertTrue(app.buttons["Choose a folder"].waitForNonExistence(timeout: 10))

        // A test on the page about progress.
        press("Progress", in: app)
        press("Knee-to-wall distance", in: app)
        for side in ["left", "right"] {
            let result = app.descendants(matching: .any)["Result, \(side)"].firstMatch
            reach(result, in: app)
            // The plus is at its right end.
            for _ in 0..<3 { result.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap() }
            let pain = app.descendants(matching: .any).matching(identifier: "Pain during the test").element(boundBy: side == "left" ? 0 : 1)
            reach(pain, in: app)
            pain.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
        }
        press("Save", in: app)
        XCTAssertTrue(app.staticTexts["Every result"].waitForExistence(timeout: 10), "the picture of the test does not come")
        press("Close", in: app)
        // The copy follows a moment after the last change.
        Thread.sleep(forTimeInterval: 5)
        let copy = try newestCopy()
        XCTAssertEqual((copy["sessions"] as? [Any])?.count, 1)
        XCTAssertEqual((copy["tests"] as? [Any])?.count, 2)
        try text(copy).write(to: Self.before, atomically: true, encoding: .utf8)
    }

    @MainActor func testAfterAFreshInstall() throws {
        continueAfterFailure = false
        addTeardownBlock { await Self.photograph("restore-after") }
        let app = open()
        // Nothing is left of the training in the app itself.
        press("Bring back your training", in: app)
        press("Choose the folder", in: app)
        press("Bring it back", in: app)
        allowReminders()
        let news = NSPredicate(format: "label CONTAINS '1 session and 2 test results are back.'")
        XCTAssertTrue(app.descendants(matching: .any).matching(news).firstMatch.waitForExistence(timeout: 20), "the training is not back")
        XCTAssertTrue(app.staticTexts["Today’s work is done"].exists)
        press("Progress", in: app)
        XCTAssertTrue(app.staticTexts["1 day strong"].waitForExistence(timeout: 10), "the streak is not back")
        press("Today", in: app)

        // Everything, to the last answer. The app goes on writing into the same folder, so its next copy shows what it holds now.
        Thread.sleep(forTimeInterval: 5)
        let copies = try FileManager.default.contentsOfDirectory(atPath: Self.folder.path).filter { $0.hasSuffix(".json") }
        for name in copies { try FileManager.default.removeItem(at: Self.folder.appendingPathComponent(name)) }
        press("Setup", in: app)
        press("Backup", in: app)
        press("Choose another folder", in: app)
        Thread.sleep(forTimeInterval: 5)
        XCTAssertEqual(try text(newestCopy()), try String(contentsOf: Self.before, encoding: .utf8), "something in the copy has changed")
    }

    @MainActor private func open() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-still", "-speed", "20", "-folder", Self.folder.path]
        app.launch()
        return app
    }

    /// The newest copy, without the moment it was written.
    private func newestCopy() throws -> [String: Any] {
        let names = try FileManager.default.contentsOfDirectory(atPath: Self.folder.path).filter { $0.hasPrefix("Volund ") && $0.hasSuffix(".json") }
        let data = try Data(contentsOf: Self.folder.appendingPathComponent(XCTUnwrap(names.max(), "there is no copy")))
        let whole = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var record = try XCTUnwrap(whole["record"] as? [String: Any])
        record["settings"] = whole["settings"]
        return record
    }

    /// The same words for the same content. A set has no order of its own, so every list is put in one here; AppLogic tests that the
    /// record itself comes back equal.
    private func text(_ copy: [String: Any]) throws -> String {
        func line(_ value: Any) throws -> String {
            if let table = value as? [String: Any] { return try "{" + table.keys.sorted().map { try "\($0): " + line(table[$0]!) }.joined(separator: ",\n") + "}" }
            if let list = value as? [Any] { return try "[" + list.map(line).sorted().joined(separator: ",\n") + "]" }
            return "\(value)"
        }
        return try line(copy)
    }

    @MainActor private func allowReminders() {
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        if allow.waitForExistence(timeout: 10) { allow.tap() }
    }

    @MainActor private func answerNoPain(in app: XCUIApplication) {
        let bar = app.descendants(matching: .any)["Left ankle"].firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 10), "the pain question is missing")
        bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
        XCTAssertEqual(bar.value as? String, "0 of 10, No pain")
    }

    /// Moves the page until the whole element stands above the buttons at its foot.
    @MainActor private func reach(_ element: XCUIElement, in app: XCUIApplication) {
        let foot = app.descendants(matching: .any)["foot"].firstMatch
        for _ in 0..<8 where !element.exists || element.frame.maxY > foot.frame.minY {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.015, dy: 0.6)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.015, dy: 0.4)))
            Thread.sleep(forTimeInterval: 0.7)
        }
        XCTAssertTrue(element.exists, "\(element) is missing")
    }

    @MainActor private func press(_ name: String, in app: XCUIApplication) {
        let button = app.buttons[name].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 10), "\(name) is missing")
        let foot = app.descendants(matching: .any)["foot"].firstMatch
        if foot.exists, button.frame.maxY > foot.frame.minY, !foot.buttons[name].exists { reach(button, in: app) }
        button.tap()
    }

    @MainActor private static func photograph(_ name: String) {
        XCTContext.runActivity(named: name) { activity in
            let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            picture.name = "\(name)-light"
            picture.lifetime = .keepAlways
            activity.add(picture)
        }
    }
}
