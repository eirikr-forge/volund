import XCTest

/// The figure stands there every time a session begins, whatever happened before. Each session is begun as a person does it: from
/// the home screen, with the question about pain, and Start.
final class FigureTests: XCTestCase {
    private enum Way: String, CaseIterable {
        /// Start is pressed as soon as it can be.
        case quick
        /// Someone reads the page first.
        case slow
        /// Back to the home screen, and in again at once.
        case twice
        /// To the music app and back, with the page open.
        case away
        /// Straight after another session, as the second of the day.
        case again
    }

    @MainActor func testTheFigureIsThereInEverySession() throws {
        continueAfterFailure = true
        for launch in 1...2 {
            let app = XCUIApplication()
            app.launchArguments = ["-screen", "home"]
            app.launch()
            for way in Way.allCases {
                press("train", in: app)
                switch way {
                case .quick, .again: break
                case .slow: Thread.sleep(forTimeInterval: 6)
                case .twice:
                    press("Back", in: app)
                    press("train", in: app)
                case .away:
                    XCUIDevice.shared.press(.home)
                    Thread.sleep(forTimeInterval: 4)
                    app.activate()
                }
                answerNoPain(in: app)
                press("Start", in: app)
                XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 20), "the session does not begin")
                Thread.sleep(forTimeInterval: 2.5)
                let early = try look(app, "figure-\(launch)-\(way)-early-dark")
                Thread.sleep(forTimeInterval: 4)
                let late = try look(app, "figure-\(launch)-\(way)-late-dark")
                let words = "launch \(launch), \(way): \(early) then \(late) of 1000 points are steel"
                XCTContext.runActivity(named: "MEASURED figure \(words)") { _ in }
                XCTAssertGreaterThan(early, 15, "NO FIGURE at first, \(words)")
                XCTAssertGreaterThan(late, 15, "NO FIGURE, \(words)")
                press("Pause", in: app)
                press("Finish here", in: app)
                press("Finish the session", in: app)
                XCTAssertTrue(app.buttons["train"].waitForExistence(timeout: 20), "the home screen does not come back")
            }
            app.terminate()
        }
    }

    /// How much of the place where a part of every figure stands is light steel, in thousandths. The ground, the floor and its
    /// lines are far darker, and neither the number nor a word reaches this place.
    @MainActor private func look(_ app: XCUIApplication, _ name: String) throws -> Int {
        let picture = app.screenshot()
        let attachment = XCTAttachment(screenshot: picture)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        let whole = try XCTUnwrap(picture.image.cgImage)
        let (width, height) = (Double(whole.width), Double(whole.height))
        let part = try XCTUnwrap(whole.cropping(to: CGRect(x: width * 0.48, y: height * 0.34, width: width * 0.42, height: height * 0.30)))
        var bytes = [UInt8](repeating: 0, count: part.width * part.height * 4)
        let isDrawn = bytes.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress, width: part.width, height: part.height, bitsPerComponent: 8, bytesPerRow: part.width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            context.draw(part, in: CGRect(x: 0, y: 0, width: part.width, height: part.height))
            return true
        }
        XCTAssertTrue(isDrawn)
        var light = 0
        for at in stride(from: 0, to: bytes.count, by: 4) where Int(bytes[at]) + Int(bytes[at + 1]) + Int(bytes[at + 2]) > 270 { light += 1 }
        return light * 1_000 / (part.width * part.height)
    }

    @MainActor private func answerNoPain(in app: XCUIApplication) {
        let bar = app.descendants(matching: .any)["Left ankle"].firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 10), "the pain question is missing")
        bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
    }

    @MainActor private func press(_ name: String, in app: XCUIApplication) {
        let button = app.buttons[name].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 10), "\(name) is missing")
        button.tap()
    }
}
