import XCTest

/// Goes through the setup as a new user would, on the real store, and closes the app twice on the way.
final class SetupTests: XCTestCase {
    @MainActor func testANewUserReachesTheEnd() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        press("Begin", in: app)
        press("I have read this", in: app)

        XCTAssertTrue(app.buttons["Bounce"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Go on"].isEnabled, "a goal has to be chosen")
        press("Bounce", in: app)
        press("Go on", in: app)
        press("Some training", in: app)
        press("Go on", in: app)

        press("Left ankle", in: app)
        XCTAssertTrue(app.buttons["Protect it"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Protect it"].isEnabled)
        press("Rebuild", in: app)
        // The Done key puts the keyboard away and adds no line.
        let words = app.descendants(matching: .any)["own-words"].firstMatch
        XCTAssertTrue(words.waitForExistence(timeout: 10), "the text box is missing")
        XCTAssertEqual(words.label, "Your own words")
        words.tap()
        words.typeText("Rolled it\n")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 10), "the keyboard stays")
        XCTAssertEqual(words.value as? String, "Rolled it")
        press("Protect it", in: app)
        XCTAssertTrue(app.buttons["Left ankle"].firstMatch.waitForExistence(timeout: 10))
        press("Go on", in: app)

        let monday = app.buttons["Monday"]
        XCTAssertTrue(monday.waitForExistence(timeout: 10) && monday.isSelected)
        for day in ["Monday", "Wednesday", "Friday"] { app.buttons[day].tap() }
        XCTAssertFalse(monday.isSelected)
        XCTAssertFalse(app.buttons["Go on"].isEnabled, "a day has to be chosen")
        press("Sunday", in: app)
        press("Go on", in: app)

        // Closed in the middle: every answer so far is still there.
        XCTAssertTrue(app.buttons["Remind me"].waitForExistence(timeout: 10))
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["Remind me"].waitForExistence(timeout: 20), "the setup goes on where it stopped")
        XCTAssertTrue(app.buttons["Remind me"].isSelected)
        press("Go on", in: app)
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        if allow.waitForExistence(timeout: 10) { allow.tap() }
        press("Dumbbell", in: app)
        press("Go on", in: app)
        XCTAssertTrue(app.staticTexts["Where do you start?"].waitForExistence(timeout: 10), "a hurt ankle skips the rope question")
        press("Later", in: app)
        XCTAssertTrue(app.staticTexts["The iron is hot"].waitForExistence(timeout: 10))
        press("Begin training", in: app)
        XCTAssertTrue(app.buttons["See today’s session"].waitForExistence(timeout: 10))

        // The setup never comes back, and the session keeps to the answers.
        app.terminate()
        app.launch()
        press("See today’s session", in: app)
        XCTAssertTrue(app.staticTexts["Today’s session"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Landing load at most 1 for your left ankle"].waitForExistence(timeout: 10))
    }

    @MainActor private func press(_ name: String, in app: XCUIApplication) {
        let button = app.buttons[name].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 10), "\(name) is missing")
        button.tap()
    }
}
