import XCTest

/// Measures how long Xcode needs for each kind of audit on the home screen, where it sometimes never comes to an end. Only the
/// part "probe" of the cloud build runs this. Beside it the log says how busy the app and Apple's test tool are at that moment.
final class ProbeTests: XCTestCase {
    private var findings = 0

    @MainActor func testTheAuditsOfTheHomeScreen() {
        continueAfterFailure = true
        let kinds: [(String, XCUIAccessibilityAuditType)] = [
            ("contrast", .contrast), ("elementDetection", .elementDetection), ("hitRegion", .hitRegion),
            ("sufficientElementDescription", .sufficientElementDescription), ("dynamicType", .dynamicType), ("textClipped", .textClipped),
            ("trait", .trait), ("all", .all),
        ]
        for (screen, more) in [("home", ["-week"]), ("home", []), ("home", [])] {
            let app = XCUIApplication()
            app.launchArguments = ["-still", "-screen", screen] + more
            app.launch()
            XCTAssertTrue(app.buttons.firstMatch.waitForExistence(timeout: 20))
            for page in 1...2 {
                Thread.sleep(forTimeInterval: 2)
                for (name, kind) in kinds {
                    findings = 0
                    let began = Date.now
                    var end = "done"
                    do {
                        try app.performAccessibilityAudit(for: kind) { _ in
                            self.findings += 1
                            return true
                        }
                    } catch { end = "stopped, code \((error as NSError).code)" }
                    let seconds = Int(Date.now.timeIntervalSince(began))
                    // How quickly the app itself still answers.
                    let asked = Date.now
                    let isThere = app.buttons["train"].firstMatch.exists
                    let answer = Int(Date.now.timeIntervalSince(asked) * 1000)
                    let line = "PROBE \(screen)\(more.joined()) page \(page) \(name): \(seconds) s, \(findings) findings, \(end), the app answers in \(answer) ms, \(isThere)"
                    XCTContext.runActivity(named: line) { _ in }
                }
                app.swipeUp()
            }
        }
    }
}
