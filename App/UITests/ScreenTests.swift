import XCTest

/// Opens every screen in dark and light, at the standard and the largest text size, audits it, and takes its picture.
final class ScreenTests: XCTestCase {
    @MainActor func testOpeningDark() throws { try check("opening", .dark) }
    @MainActor func testOpeningLight() throws { try check("opening", .light) }
    @MainActor func testDaysDark() throws { try check("days", .dark) }
    @MainActor func testDaysLight() throws { try check("days", .light) }
    @MainActor func testDebugDark() throws { try check("debug", .dark) }
    @MainActor func testDebugLight() throws { try check("debug", .light) }

    @MainActor func testChoosingDays() {
        let app = open("days", largeText: false)
        let monday = app.buttons["Monday"]
        XCTAssertTrue(monday.waitForExistence(timeout: 10))
        XCTAssertTrue(monday.isSelected)
        for day in ["Monday", "Wednesday", "Friday"] { app.buttons[day].tap() }
        XCTAssertFalse(monday.isSelected)
        XCTAssertFalse(app.buttons["See an example session"].isEnabled)
        app.buttons["Sunday"].tap()
        XCTAssertTrue(app.buttons["Sunday"].isSelected)
        app.buttons["See an example session"].tap()
        XCTAssertTrue(app.staticTexts["Example session"].waitForExistence(timeout: 10))
    }

    @MainActor private func open(_ screen: String, largeText: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-screen", screen]
        if largeText { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }
        app.launch()
        return app
    }

    @MainActor private func check(_ screen: String, _ appearance: XCUIDevice.Appearance) throws {
        // One finding must not hide the next: the pictures and the other sizes are still needed.
        continueAfterFailure = true
        XCUIDevice.shared.appearance = appearance
        for largeText in [false, true] {
            let app = open(screen, largeText: largeText)
            XCTAssertTrue(app.buttons.firstMatch.waitForExistence(timeout: 20))
            let name = "\(screen)-\(appearance == .dark ? "dark" : "light")-\(largeText ? "largest" : "standard")"
            for page in 1...(largeText ? 4 : 2) {
                keep(app.screenshot(), as: "\(name)-\(page)")
                if page == 1 { try app.performAccessibilityAudit() }
                app.swipeUp()
            }
        }
    }

    @MainActor private func keep(_ picture: XCUIScreenshot, as name: String) {
        let attachment = XCTAttachment(screenshot: picture)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
