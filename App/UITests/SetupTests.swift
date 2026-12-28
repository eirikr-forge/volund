import XCTest

/// Goes through the setup and the first sessions as a new user would, on the real store, and closes the app on the way.
final class SetupTests: XCTestCase {
    @MainActor func testANewUserReachesTheEnd() {
        continueAfterFailure = false
        addTeardownBlock { await Self.photographTheEnd() }
        let app = XCUIApplication()
        app.launch()
        press("Begin", in: app)
        press("I have read this", in: app)

        XCTAssertTrue(app.buttons["Bounce"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Continue"].isEnabled, "a goal has to be chosen")
        press("Bounce", in: app)
        press("Continue", in: app)
        press("Some training", in: app)
        press("Continue", in: app)

        press("Left ankle", in: app)
        XCTAssertTrue(app.buttons["Save"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Save"].isEnabled)
        press("Rebuild", in: app)
        // The Done key puts the keyboard away and adds no line.
        let words = app.descendants(matching: .any)["own-words"].firstMatch
        XCTAssertTrue(words.waitForExistence(timeout: 10), "the text box is missing")
        XCTAssertEqual(words.label, "Your own words")
        words.tap()
        words.typeText("Rolled it\n")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 10), "the keyboard stays")
        XCTAssertEqual(words.value as? String, "Rolled it")
        press("Save", in: app)
        // The figure has a button with this name, and the row that shows the answer is the second one. It has to be in sight.
        let row = app.buttons.matching(identifier: "Left ankle").element(boundBy: 1)
        XCTAssertTrue(row.waitForExistence(timeout: 10), "the answer is not shown")
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertTrue(row.isHittable, "the answer is out of sight")
        press("Continue", in: app)

        let monday = app.buttons["Monday"]
        XCTAssertTrue(monday.waitForExistence(timeout: 10) && monday.isSelected)
        for day in ["Monday", "Wednesday", "Friday"] { app.buttons[day].tap() }
        XCTAssertFalse(monday.isSelected)
        XCTAssertFalse(app.buttons["Continue"].isEnabled, "a day has to be chosen")
        press("Sunday", in: app)
        press("Continue", in: app)

        // Closed in the middle: every answer so far is still there.
        let reminder = app.descendants(matching: .any)["Remind me"].firstMatch
        XCTAssertTrue(reminder.waitForExistence(timeout: 10))
        app.terminate()
        app.launch()
        XCTAssertTrue(reminder.waitForExistence(timeout: 20), "the setup goes on where it stopped")
        XCTAssertEqual(reminder.value as? String, "On")
        press("Continue", in: app)
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        if allow.waitForExistence(timeout: 10) { allow.tap() }
        press("Two dumbbells", in: app)
        press("Continue", in: app)
        XCTAssertTrue(app.staticTexts["Where are you starting from?"].waitForExistence(timeout: 10), "a hurt ankle skips the rope question")
        press("Later", in: app)
        XCTAssertTrue(app.staticTexts["The iron is hot"].waitForExistence(timeout: 10))
        press("Begin training", in: app)
        XCTAssertTrue(app.buttons["train"].waitForExistence(timeout: 10))

        // The setup never comes back. A whole session, twenty times as fast: after Start, nobody touches the screen.
        app.terminate()
        app.launchArguments = ["-still", "-speed", "20"]
        app.launch()
        press("train", in: app)
        XCTAssertTrue(app.buttons["Start"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Start"].isEnabled, "pain has to be answered")
        answerNoPain(in: app)
        press("Time and energy", in: app)
        press("7 minutes", in: app)
        press("Start", in: app)
        XCTAssertTrue(app.staticTexts["Forged"].waitForExistence(timeout: 180), "the session does not reach its end by itself")
        press("Continue", in: app)
        answerNoPain(in: app)
        press("Save", in: app)
        XCTAssertTrue(app.staticTexts["Today’s work is done"].waitForExistence(timeout: 10))

        // Now there is something to lose, so it asks once about a folder for the copies.
        for _ in 0..<3 where !app.buttons["Choose a folder"].isHittable { app.swipeUp() }
        XCTAssertTrue(app.buttons["Choose a folder"].exists, "the backup is not offered")
        // Xcode calls a button hittable that is still under the one at the foot.
        let (later, foot) = (app.buttons["Not now"].firstMatch, app.descendants(matching: .any)["foot"].firstMatch)
        for _ in 0..<3 where later.frame.maxY > foot.frame.minY { app.swipeUp() }
        press("Not now", in: app)
        XCTAssertTrue(app.buttons["Choose a folder"].waitForNonExistence(timeout: 10))

        // Another one, long enough for all that follows. Away for a moment, it goes on by itself.
        press("train", in: app)
        answerNoPain(in: app)
        press("Time and energy", in: app)
        press("25 minutes", in: app)
        press("Start", in: app)
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 20))
        // A swipe skips, and one tap takes it back.
        app.descendants(matching: .any)["figure"].firstMatch.swipeLeft()
        press("Undo skip", in: app)
        XCTAssertTrue(app.buttons["Undo skip"].waitForNonExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 3)
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        app.activate()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 20))
        // The pause can still be seen while the app comes back.
        XCTAssertTrue(app.buttons["Resume"].waitForNonExistence(timeout: 10), "a short absence needs no tap")
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 10))

        // Closed in the middle: it waits where it was, and what was done is kept.
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["Resume"].waitForExistence(timeout: 20), "the session is lost")
        press("Finish here", in: app)
        press("Finish the session", in: app)
        XCTAssertTrue(app.staticTexts["Session over"].waitForExistence(timeout: 20))
        press("Continue", in: app)
        press("Not now", in: app)
        XCTAssertTrue(app.buttons["How do you feel now?"].waitForExistence(timeout: 10), "the question waits on the home screen")

        // Later an answer changes. A new tool takes three taps from the home screen, and a new injury five.
        press("Setup", in: app)
        press("Tools", in: app)
        XCTAssertFalse(app.buttons["Resistance band"].isSelected)
        press("Resistance band", in: app)
        XCTAssertTrue(app.buttons["Resistance band"].isSelected)
        press("Done", in: app)
        press("Injuries", in: app)
        press("Right knee", in: app)
        XCTAssertFalse(app.buttons["Save"].isEnabled)
        press("Rebuild", in: app)
        press("Save", in: app)
        press("Done", in: app)
        // The whole app changes its colours at once.
        press("Theme", in: app)
        press("Pine", in: app)
        let pine = app.buttons.matching(NSPredicate(format: "label == 'Pine' AND selected == true"))
        XCTAssertTrue(pine.firstMatch.waitForExistence(timeout: 10), "the theme is not chosen")
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label IN {'Midnight', 'Charcoal', 'Pine', 'Dusk'} AND selected == true")).count, 1)
        press("Done", in: app)
        // Kept, and asked about before the next session.
        app.terminate()
        app.launch()
        press("train", in: app)
        XCTAssertTrue(app.descendants(matching: .any)["Right knee"].firstMatch.waitForExistence(timeout: 10), "the new injury is not asked about")
        press("Back", in: app)
        press("Setup", in: app)
        XCTAssertEqual(app.buttons["Tools"].value as? String, "Two dumbbells, Resistance band")
        XCTAssertTrue((app.buttons["Theme"].value as? String)?.contains("Pine") == true, "the theme is lost")
    }

    /// Nothing is answered before the user does it.
    @MainActor private func answerNoPain(in app: XCUIApplication) {
        let bar = app.descendants(matching: .any)["Left ankle"].firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 10), "the pain question is missing")
        XCTAssertEqual(bar.value as? String, "Not answered")
        // "No pain" is the wide cell at the top.
        bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
        XCTAssertEqual(bar.value as? String, "0 of 10, No pain")
    }

    /// A picture of the end of the walk, or of the place where it stopped.
    @MainActor private static func photographTheEnd() {
        XCTContext.runActivity(named: "The end of the walk") { activity in
            let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            picture.name = "end-of-the-walk-light"
            picture.lifetime = .keepAlways
            activity.add(picture)
        }
    }

    @MainActor private func press(_ name: String, in app: XCUIApplication) {
        let button = app.buttons[name].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 10), "\(name) is missing")
        button.tap()
    }
}
