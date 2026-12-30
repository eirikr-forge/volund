import XCTest

/// What every walk through the app does. A test that needs more care on the way has its own.
class Walk: XCTestCase {
    @MainActor func press(_ name: String, in app: XCUIApplication) {
        let button = app.buttons[name].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 10), "\(name) is missing")
        button.tap()
    }

    @MainActor func answerNoPain(in app: XCUIApplication) {
        let bar = app.descendants(matching: .any)["Left ankle"].firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 10), "the pain question is missing")
        // "No pain" is the wide cell at the top.
        bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
        XCTAssertEqual(bar.value as? String, "0 of 10, No pain")
    }

    /// The iPhone's own question.
    @MainActor func allowReminders() {
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        if allow.waitForExistence(timeout: 10) { allow.tap() }
    }

    /// A hurt ankle, two dumbbells, and every day kept as it is offered.
    @MainActor func answerTheSetup(in app: XCUIApplication) {
        for name in ["Begin", "I have read this", "Bounce", "Continue", "Some training", "Continue", "Left ankle", "Rebuild", "Save"] { press(name, in: app) }
        Thread.sleep(forTimeInterval: 1.5)
        press("Continue", in: app)
        XCTAssertTrue(app.buttons["Monday"].waitForExistence(timeout: 10))
        press("Continue", in: app)
        XCTAssertTrue(app.descendants(matching: .any)["Remind me"].firstMatch.waitForExistence(timeout: 10))
        press("Continue", in: app)
        allowReminders()
        for name in ["Two dumbbells", "Continue", "Later", "Begin training"] { press(name, in: app) }
        XCTAssertTrue(app.buttons["train"].waitForExistence(timeout: 20), "the setup does not end")
    }

    @MainActor func keep(_ picture: XCUIScreenshot, as name: String) {
        let attachment = XCTAttachment(screenshot: picture)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
