import AVFoundation
import XCTest

/// The figure stands there every time a session begins, whatever happened before. Each session is begun as a person does it: from
/// the home screen, with the question about pain, and Start.
final class FigureTests: Walk {
    private enum Way: Equatable, CustomStringConvertible {
        /// Start is pressed as soon as it can be.
        case quick
        /// To the music app and back, with the page open.
        case away
        /// Someone reads the page first.
        case slow
        /// Back to the home screen, and in again at once.
        case twice
        /// Off to the music app so many seconds after the page opened, while the figure may still be being built.
        case gone(Double)

        static let all: [Way] = [.quick, .away, .slow, .twice]
        var description: String {
            switch self {
            case .quick: "quick"
            case .away: "away"
            case .slow: "slow"
            case .twice: "twice"
            case .gone(let seconds): "gone-\(Int(seconds * 10))"
            }
        }
    }

    /// The app as it is on a phone: with its own store, opened anew before every session, and with music playing in every other
    /// one. Nothing here needs a test switch, so this also runs with the app that is released.
    @MainActor func testAfterEveryColdStart() throws {
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launch()
        if app.buttons["Begin"].waitForExistence(timeout: 20) { answerTheSetup(in: app) }
        let music = Music()
        for (number, way) in [Way.quick, .gone(0), .gone(0.3), .gone(0.8), .gone(1.5), .gone(3), .twice, .slow, .gone(0), .quick].enumerated() {
            app.terminate()
            if number % 2 == 1 { music.play() } else { music.stop() }
            app.launch()
            try begin(app, way, "cold-\(number)-\(way)\(number % 2 == 1 ? "-music" : "")", note: music.isPlaying ? ", with music" : "")
            finish(app)
        }
        music.stop()
        app.terminate()
    }

    /// On Today the trainer takes the place of the picture and moves. The body that remembers stands on Body right after it, and a session
    /// takes the figure over from there.
    @MainActor func testTheTrainerMovesOnToday() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-screen", "home"]
        app.launch()
        XCTAssertTrue(app.buttons["train"].firstMatch.waitForExistence(timeout: 20))
        Thread.sleep(forTimeInterval: 14)
        var seen: Set<Data> = []
        for number in 1...4 {
            let picture = app.screenshot()
            keep(picture, as: "today-moves-\(number)-dark")
            if let whole = picture.image.cgImage, let part = whole.cropping(to: CGRect(x: 0, y: whole.height / 4, width: whole.width, height: whole.height / 3)), let data = UIImage(cgImage: part).pngData() { seen.insert(data) }
            Thread.sleep(forTimeInterval: 0.7)
        }
        XCTAssertGreaterThan(seen.count, 1, "the trainer on Today stands still")
        // A finger that goes sideways turns the trainer, and one that goes up moves the page.
        let start = app.buttons["train"].firstMatch
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.45)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.45)))
        Thread.sleep(forTimeInterval: 0.6)
        keep(app.screenshot(), as: "today-turned-dark")
        let before = start.frame.minY
        for _ in 0..<2 where start.exists && start.frame.minY > before - 100 { app.swipeUp() }
        Thread.sleep(forTimeInterval: 1)
        keep(app.screenshot(), as: "today-moves-below-dark")
        XCTAssertLessThan(start.frame.minY, before - 100, "the page with the trainer cannot be moved")
        app.tabBars.buttons["Body"].firstMatch.tap()
        for seconds in [1, 4, 10] {
            Thread.sleep(forTimeInterval: seconds == 1 ? 1 : seconds == 4 ? 3 : 6)
            keep(app.screenshot(), as: "today-then-body-\(seconds)-dark")
        }
        app.tabBars.buttons["Today"].firstMatch.tap()
        for seconds in [1, 4, 10] {
            Thread.sleep(forTimeInterval: seconds == 1 ? 1 : seconds == 4 ? 3 : 6)
            keep(app.screenshot(), as: "today-again-\(seconds)-dark")
        }
        app.terminate()
    }

    /// A second session without closing the app, as on a day with two.
    @MainActor func testInOneLaunch() throws {
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launchArguments = ["-screen", "home"]
        app.launch()
        for way in Way.all {
            try begin(app, way, "warm-\(way)")
            finish(app)
        }
        app.terminate()
    }

    /// What can go wrong on a slower iPhone, brought about on purpose: the stage, its light or its view comes seconds late, parts cannot
    /// be built at the first try, or in the middle of it all the figure leaves its view, the camera looks past it, or nothing of it is
    /// drawn. Or the light of the room never comes, or the lit steel is never drawn, whatever is tried. The figure has to be there all
    /// the same, a little later.
    @MainActor func testWhenSomethingGoesWrong() throws {
        continueAfterFailure = true
        for fault in FigureTests.faults {
            let app = XCUIApplication()
            app.launchArguments = ["-screen", "home"] + fault
            app.launch()
            let name = "fault\(fault.joined(separator: "-"))"
            try begin(app, .quick, name, isLate: true)
            finish(app)
            writeDownTheNotes(app, name)
            app.terminate()
        }
    }

    private static let faults = [["-late-stage", "7"], ["-late-room", "7"], ["-late-view", "7"], ["-lost-parts", "9"], ["-lost-parts", "21"], ["-stuck-part", "600"], ["-lost-view", "1"], ["-astray", "1"], ["-unseen", "1"],
        ["-no-glow", "1"], ["-dull", "1"]]

    /// Both people are found by the app on its own screen, so it never takes one of them for a missing figure.
    @MainActor func testManAndWomanAreFound() throws {
        continueAfterFailure = true
        for skin in ["man", "woman"] {
            let app = XCUIApplication()
            app.launchArguments = ["-screen", "home", "-skin", skin]
            app.launch()
            try begin(app, .quick, "skin-\(skin)", least: 230)
            finish(app)
            writeDownTheNotes(app, skin)
            let good = NSPredicate(format: "label MATCHES %@", "(?s).*the screen shows (100|[3-9][0-9]) % of the body.*")
            XCTAssertTrue(app.descendants(matching: .any).matching(good).firstMatch.exists, "the app does not find \(skin) on its own screen")
            app.terminate()
        }
    }

    /// The button for the day when it is missing all the same, and what the page with the technical details then says.
    @MainActor func testTheFigureIsShownAgain() throws {
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launchArguments = ["-screen", "home"]
        app.launch()
        try begin(app, .quick, "asked-before")
        press("Pause", in: app)
        press("Figure missing? Show it again", in: app)
        Thread.sleep(forTimeInterval: 1)
        press("Resume", in: app)
        Thread.sleep(forTimeInterval: 4)
        let steel = try look(app, "figure-asked-after-dark")
        XCTAssertGreaterThan(steel, 15, "NO FIGURE after the button, \(steel)")
        finish(app)
        writeDownTheNotes(app, "asked")
        // The button alone brought it back, and the app had nothing to do after it.
        let lost = NSPredicate(format: "label CONTAINS 'it had left the view'")
        XCTAssertFalse(app.descendants(matching: .any).matching(lost).firstMatch.exists, "the button did not bring the figure back into its view")
        // The app finds the body where it has to be, so it would notice if it were not there.
        let good = NSPredicate(format: "label MATCHES %@", "(?s).*the screen shows (100|[6-9][0-9]) % of the body.*")
        XCTAssertTrue(app.descendants(matching: .any).matching(good).firstMatch.exists, "the app does not find the figure on its own screen")
        app.swipeUp()
        _ = try look(app, "figure-notes-dark")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'You asked for it'")).firstMatch.exists)
    }

    // MARK: One session

    /// - Parameter isLate: only its second picture has to show the figure.
    @MainActor private func begin(_ app: XCUIApplication, _ way: Way, _ name: String, note: String = "", isLate: Bool = false, least: Int = 270) throws {
        press("train", in: app)
        switch way {
        case .quick: break
        case .slow: Thread.sleep(forTimeInterval: 6)
        case .twice:
            press("Back", in: app)
            press("train", in: app)
        case .away:
            leave(app)
        case .gone(let seconds):
            Thread.sleep(forTimeInterval: seconds)
            leave(app)
        }
        answerNoPain(in: app)
        press("Start", in: app)
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 20), "the session does not begin")
        Thread.sleep(forTimeInterval: 2.5)
        let early = try look(app, "figure-\(name)-early-dark", least: least)
        Thread.sleep(forTimeInterval: isLate ? 9 : 4)
        let late = try look(app, "figure-\(name)-late-dark", least: least)
        let words = "\(name)\(note): \(early) then \(late) of 1000 points are steel"
        XCTContext.runActivity(named: "MEASURED figure \(words)") { _ in }
        if !isLate { XCTAssertGreaterThan(early, 15, "NO FIGURE at first, \(words)") }
        XCTAssertGreaterThan(late, 15, "NO FIGURE, \(words)")
    }

    /// What the page with the technical details says about the last session, for the log of the build.
    @MainActor private func writeDownTheNotes(_ app: XCUIApplication, _ name: String) {
        press("Setup", in: app)
        press("Technical details", in: app)
        let notes = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'parts built'"))
        XCTAssertTrue(notes.firstMatch.waitForExistence(timeout: 10), "there is no note about the figure")
        for index in 0..<min(4, notes.count) { XCTContext.runActivity(named: "MEASURED note \(name) \(index): \(notes.element(boundBy: index).label)") { _ in } }
    }

    @MainActor private func leave(_ app: XCUIApplication) {
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 4)
        app.activate()
    }

    @MainActor private func finish(_ app: XCUIApplication) {
        press("Pause", in: app)
        press("Finish here", in: app)
        press("Finish the session", in: app)
        // On a slow Mac the first exercise is done by now, and then the end shows it before the home screen comes.
        let (home, onward) = (app.buttons["train"], app.buttons["Continue"].firstMatch)
        let late = Date.now + 20
        while !home.exists, !onward.exists, Date.now < late { Thread.sleep(forTimeInterval: 0.3) }
        if !home.exists, onward.exists { onward.tap() }
        XCTAssertTrue(home.waitForExistence(timeout: 20), "the home screen does not come back")
    }

    /// How much of the place where a part of every figure stands is as light as the figure, in thousandths. The ground, the floor and its
    /// lines are far darker, and neither the number nor a word reaches this place.
    @MainActor private func look(_ app: XCUIApplication, _ name: String, least: Int = 270) throws -> Int {
        let picture = app.screenshot()
        keep(picture, as: name)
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
        for at in stride(from: 0, to: bytes.count, by: 4) where Int(bytes[at]) + Int(bytes[at + 1]) + Int(bytes[at + 2]) > least { light += 1 }
        return light * 1_000 / (part.width * part.height)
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
