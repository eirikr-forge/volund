import XCTest

/// Opens every screen in dark and light, at the standard and the largest text size, audits it, and takes its picture.
final class ScreenTests: XCTestCase {
    @MainActor func testOpening() throws { try check("opening") }
    @MainActor func testNotice() throws { try check("notice") }
    @MainActor func testGoals() throws { try check("goals") }
    @MainActor func testLevel() throws { try check("level") }
    @MainActor func testInjuries() throws { try check("injuries") }
    @MainActor func testInjurySheet() throws { try check("injuries", sheet: true) }
    @MainActor func testDays() throws { try check("days") }
    @MainActor func testReminder() throws { try check("reminder") }
    @MainActor func testEquipment() throws { try check("equipment") }
    @MainActor func testRope() throws { try check("rope") }
    @MainActor func testTests() throws { try check("tests") }
    @MainActor func testTestSheet() throws { try check("tests", sheet: true) }
    @MainActor func testReady() throws { try check("ready") }
    @MainActor func testHome() throws { try check("home") }
    @MainActor func testSession() throws { try check("session") }
    @MainActor func testWorkshop() throws { try check("workshop") }
    @MainActor func testDebug() throws { try check("debug") }

    @MainActor private func open(_ screen: String, sheet: Bool = false, largeText: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-screen", screen] + (sheet ? ["-sheet"] : [])
        if largeText { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }
        app.launch()
        return app
    }

    @MainActor private func check(_ screen: String, sheet: Bool = false) throws {
        // One finding must not hide the next: the pictures and the other sizes are still needed.
        continueAfterFailure = true
        for (appearance, look) in [(XCUIDevice.Appearance.dark, "dark"), (.light, "light")] {
            XCUIDevice.shared.appearance = appearance
            for largeText in [false, true] {
                let app = open(screen, sheet: sheet, largeText: largeText)
                XCTAssertTrue(app.buttons.firstMatch.waitForExistence(timeout: 20))
                if sheet { XCTAssertTrue(app.buttons["Cancel"].firstMatch.waitForExistence(timeout: 10) || app.buttons["It no longer hurts"].exists) }
                let name = "\(screen)\(sheet ? "-sheet" : "")-\(look)-\(largeText ? "largest" : "standard")"
                for page in 1...(largeText ? 4 : 2) {
                    keep(app.screenshot(), as: "\(name)-\(page)")
                    if page == 1 { try audit(app, name) }
                    app.swipeUp()
                }
            }
        }
    }

    /// Every finding is written down with the screen and the element it is about, so it can be fixed from the log alone.
    @MainActor private func audit(_ app: XCUIApplication, _ name: String) throws {
        try app.performAccessibilityAudit { issue in
            let element = issue.element.map { "\($0.elementType.rawValue) '\($0.label)' \($0.frame)" } ?? "no element"
            XCTFail("AUDIT \(name): \(issue.compactDescription) | \(element)")
            return true
        }
    }

    @MainActor private func keep(_ picture: XCUIScreenshot, as name: String) {
        let attachment = XCTAttachment(screenshot: picture)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
