import XCTest

/// Goes through the setup and the first sessions as a new user would, on the real store, and closes the app on the way.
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
        XCTAssertTrue(app.buttons["train"].waitForExistence(timeout: 10))

        // The setup never comes back. A whole session, twenty times as fast: after Start, nobody touches the screen.
        app.terminate()
        app.launchArguments = ["-speed", "20"]
        app.launch()
        press("train", in: app)
        XCTAssertTrue(app.buttons["Start"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Start"].isEnabled, "pain has to be answered")
        answerNoPain(in: app)
        press("7 minutes", in: app)
        press("Start", in: app)
        XCTAssertTrue(app.staticTexts["Forged"].waitForExistence(timeout: 180), "the session does not reach its end by itself")
        answerNoPain(in: app)
        press("Save", in: app)
        XCTAssertTrue(app.staticTexts["Today’s work is done"].waitForExistence(timeout: 10))

        // Another one. Away for a moment, it goes on by itself.
        press("train", in: app)
        answerNoPain(in: app)
        press("Start", in: app)
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 20))
        Thread.sleep(forTimeInterval: 6)
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        app.activate()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["Go on"].exists, "a short absence needs no tap")

        // Closed in the middle: it waits where it was, and what was done is kept.
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["Go on"].waitForExistence(timeout: 20), "the session is lost")
        press("Finish here", in: app)
        press("Finish the session", in: app)
        XCTAssertTrue(app.staticTexts["Session over"].waitForExistence(timeout: 20))
        press("Not now", in: app)
        XCTAssertTrue(app.buttons["How do you feel now?"].waitForExistence(timeout: 10), "the question waits on the home screen")

        // Later an answer changes. A new tool takes three taps from the home screen, and a new injury five.
        press("Setup", in: app)
        press("Tools", in: app)
        XCTAssertFalse(app.buttons["Resistance band"].isSelected)
        press("Resistance band", in: app)
        XCTAssertTrue(app.buttons["Resistance band"].isSelected)
        press("Done", in: app)
        press("What hurts", in: app)
        press("Right knee", in: app)
        XCTAssertFalse(app.buttons["Protect it"].isEnabled)
        press("Rebuild", in: app)
        press("Protect it", in: app)
        press("Done", in: app)
        // Kept, and asked about before the next session.
        app.terminate()
        app.launch()
        press("train", in: app)
        XCTAssertTrue(app.descendants(matching: .any)["Right knee"].firstMatch.waitForExistence(timeout: 10), "the new injury is not asked about")
        press("Back", in: app)
        press("Setup", in: app)
        XCTAssertEqual(app.buttons["Tools"].value as? String, "Dumbbell, Resistance band")
    }

    /// Nothing is answered before the user does it.
    @MainActor private func answerNoPain(in app: XCUIApplication) {
        let bar = app.descendants(matching: .any)["Left ankle"].firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 10), "the pain question is missing")
        XCTAssertEqual(bar.value as? String, "Not answered")
        // The wide cell at the start of the bar.
        bar.coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: 0.75)).tap()
        XCTAssertEqual(bar.value as? String, "0 of 10, No pain")
    }

    @MainActor private func press(_ name: String, in app: XCUIApplication) {
        let button = app.buttons[name].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 10), "\(name) is missing")
        button.tap()
    }
}
