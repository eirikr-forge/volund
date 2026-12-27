import AVFoundation
import XCTest

/// The figure stands there every time a session begins, whatever happened before. Each session is begun as a person does it: from
/// the home screen, with the question about pain, and Start.
final class FigureTests: XCTestCase {
    private enum Way: String, CaseIterable {
        /// Start is pressed as soon as it can be.
        case quick
        /// To the music app and back, with the page open.
        case away
        /// Someone reads the page first.
        case slow
        /// Back to the home screen, and in again at once.
        case twice
    }

    /// The app as it is on a phone: with its own store, opened anew before every session, and with music playing in every other
    /// one. Nothing here needs a test switch, so this also runs with the app that is released.
    @MainActor func testAfterEveryColdStart() throws {
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launch()
        if app.buttons["Begin"].waitForExistence(timeout: 20) { answerTheSetup(in: app) }
        let music = Music()
        for (number, way) in (Way.allCases + Way.allCases).enumerated() {
            app.terminate()
            if number % 2 == 1 { music.play() } else { music.stop() }
            app.launch()
            try begin(app, way, "cold-\(number)-\(way)\(number % 2 == 1 ? "-music" : "")", note: music.isPlaying ? ", with music" : "")
            finish(app)
        }
        music.stop()
        app.terminate()
    }

    /// A second session without closing the app, as on a day with two.
    @MainActor func testInOneLaunch() throws {
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launchArguments = ["-screen", "home"]
        app.launch()
        for way in Way.allCases {
            try begin(app, way, "warm-\(way)")
            finish(app)
        }
        app.terminate()
    }

    /// What can go wrong on a slower iPhone, brought about on purpose: the stage, its light or its view comes seconds late, or parts
    /// cannot be built at the first try. The figure has to be there all the same, a little later.
    @MainActor func testWhenSomethingGoesWrong() throws {
        continueAfterFailure = true
        for fault in FigureTests.faults {
            let app = XCUIApplication()
            app.launchArguments = ["-screen", "home"] + fault
            app.launch()
            try begin(app, .quick, "fault\(fault.joined())", isLate: true)
            finish(app)
            app.terminate()
        }
    }

    private static let faults = [["-late-stage", "7"], ["-late-room", "7"], ["-late-view", "7"], ["-lost-parts", "9"]]

    // MARK: One session

    /// - Parameter isLate: only its second picture has to show the figure.
    @MainActor private func begin(_ app: XCUIApplication, _ way: Way, _ name: String, note: String = "", isLate: Bool = false) throws {
        press("train", in: app)
        switch way {
        case .quick: break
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
        let early = try look(app, "figure-\(name)-early-dark")
        Thread.sleep(forTimeInterval: isLate ? 9 : 4)
        let late = try look(app, "figure-\(name)-late-dark")
        let words = "\(name)\(note): \(early) then \(late) of 1000 points are steel"
        XCTContext.runActivity(named: "MEASURED figure \(words)") { _ in }
        if !isLate { XCTAssertGreaterThan(early, 15, "NO FIGURE at first, \(words)") }
        XCTAssertGreaterThan(late, 15, "NO FIGURE, \(words)")
    }

    @MainActor private func finish(_ app: XCUIApplication) {
        press("Pause", in: app)
        press("Finish here", in: app)
        press("Finish the session", in: app)
        XCTAssertTrue(app.buttons["train"].waitForExistence(timeout: 20), "the home screen does not come back")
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

    // MARK: The way there

    /// A hurt ankle, one dumbbell, and every day kept as it is offered.
    @MainActor private func answerTheSetup(in app: XCUIApplication) {
        for name in ["Begin", "I have read this", "Bounce", "Continue", "Some training", "Continue", "Left ankle", "Rebuild", "Save"] { press(name, in: app) }
        Thread.sleep(forTimeInterval: 1.5)
        press("Continue", in: app)
        XCTAssertTrue(app.buttons["Monday"].waitForExistence(timeout: 10))
        press("Continue", in: app)
        XCTAssertTrue(app.descendants(matching: .any)["Remind me"].firstMatch.waitForExistence(timeout: 10))
        press("Continue", in: app)
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        if allow.waitForExistence(timeout: 10) { allow.tap() }
        for name in ["Dumbbell", "Continue", "Later", "Begin training"] { press(name, in: app) }
        XCTAssertTrue(app.buttons["train"].waitForExistence(timeout: 20), "the setup does not end")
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

/// A quiet hum from another app, so the session has to share the speaker from its first second.
private final class Music {
    private var player: AVAudioPlayer?
    var isPlaying: Bool { player?.isPlaying == true }

    func play() {
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        try? AVAudioSession.sharedInstance().setActive(true)
        player = try? AVAudioPlayer(data: Music.hum)
        player?.numberOfLoops = -1
        player?.volume = 0.05
        player?.play()
    }

    func stop() {
        player?.stop()
        player = nil
        try? AVAudioSession.sharedInstance().setActive(false)
    }

    /// One second of a sound file, made here.
    private static let hum: Data = {
        let rate = 22_050
        func number<T: FixedWidthInteger>(_ value: T) -> Data { withUnsafeBytes(of: value.littleEndian) { Data($0) } }
        var file = Data("RIFF".utf8) + number(UInt32(36 + rate * 2)) + Data("WAVEfmt ".utf8) + number(UInt32(16)) + number(UInt16(1)) + number(UInt16(1))
        file += number(UInt32(rate)) + number(UInt32(rate * 2)) + number(UInt16(2)) + number(UInt16(16)) + Data("data".utf8) + number(UInt32(rate * 2))
        for index in 0..<rate { file += number(Int16(6_000 * sin(Double(index) * 2 * .pi * 220 / Double(rate)))) }
        return file
    }()
}
