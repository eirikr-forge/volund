import XCTest

/// Opens every screen at the standard and the largest text size, audits it, and takes its picture. The build runs this twice:
/// once with the Simulator set to dark, once to light, and says which in LOOK.
final class ScreenTests: XCTestCase {
    @MainActor func testOpening() throws { try check("welcome") }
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
        let look = try XCTUnwrap(ProcessInfo.processInfo.environment["LOOK"])
        for largeText in [false, true] {
            let app = open(screen, sheet: sheet, largeText: largeText)
            XCTAssertTrue(app.buttons.firstMatch.waitForExistence(timeout: 20))
            if sheet { XCTAssertTrue(app.buttons["Cancel"].firstMatch.waitForExistence(timeout: 10) || app.buttons["It no longer hurts"].exists) }
            let name = "\(screen)\(sheet ? "-sheet" : "")-\(look)-\(largeText ? "largest" : "standard")"
            for page in 1...(largeText ? 4 : 2) {
                let picture = app.screenshot()
                keep(picture, as: "\(name)-\(page)")
                if page == 1 { XCTAssertEqual(try brightness(picture) < 0.5, look == "dark", "\(name) is not \(look)") }
                if page <= 2 { try audit(app, name) }
                app.swipeUp()
            }
        }
    }

    /// How bright the ground is, from 0 to 1, at the left edge just above the end of the screen.
    @MainActor private func brightness(_ picture: XCUIScreenshot) throws -> Double {
        let image = try XCTUnwrap(picture.image.cgImage)
        let spot = try XCTUnwrap(image.cropping(to: CGRect(x: 6, y: image.height - 60, width: 4, height: 4)))
        var grey: UInt8 = 0
        let space = CGColorSpaceCreateDeviceGray()
        let context = try XCTUnwrap(CGContext(data: &grey, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 1, space: space, bitmapInfo: 0))
        context.draw(spot, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        context.flush()
        return Double(grey) / 255
    }

    /// Every finding is written down with the screen and the element it is about, so it can be fixed from the log alone.
    ///
    /// Contrast is not judged where it cannot be measured: words under the bars at the top and the foot, where they fade out,
    /// and parts Xcode cannot name, which were always rows cut by the foot. The second page audits most of them in full view,
    /// and AppLogic tests the contrast of every pair of colours. What is left out stays readable in the log.
    @MainActor private func audit(_ app: XCUIApplication, _ name: String, isSecondTry: Bool = false) throws {
        let head = app.descendants(matching: .any)["head"].firstMatch, foot = app.descendants(matching: .any)["foot"].firstMatch
        let top = head.exists ? head.frame.maxY : 47
        let bottom = (foot.exists ? foot.frame.minY : app.frame.maxY) - 36
        let ownWords = foot.exists ? Set(foot.descendants(matching: .any).allElementsBoundByIndex.map(\.label)).union([foot.label]).subtracting([""]) : []
        do {
            try app.performAccessibilityAudit { issue in
                let element = issue.element.map { "\($0.elementType.rawValue) '\($0.label)' \($0.frame)" } ?? "no element"
                let finding = "\(name): \(issue.compactDescription) | \(element)"
                if issue.auditType == .contrast {
                    let isCovered = issue.element.map { ($0.frame.minY < top || $0.frame.maxY > bottom) && !ownWords.contains($0.label) } ?? true
                    if isCovered {
                        print("NOT JUDGED \(finding) | visible from \(top) to \(bottom)")
                        return true
                    }
                }
                XCTFail("AUDIT \(finding)")
                return true
            }
        } catch where !isSecondTry {
            // The audit sometimes runs out of time on a busy Mac.
            try audit(app, name, isSecondTry: true)
        }
    }

    @MainActor private func keep(_ picture: XCUIScreenshot, as name: String) {
        let attachment = XCTAttachment(screenshot: picture)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
