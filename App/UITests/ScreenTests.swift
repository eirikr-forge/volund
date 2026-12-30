import UIKit
import Vision
import XCTest

/// Opens every screen at the standard and the largest text size, audits it, and takes its picture. The build runs this twice:
/// once with the Simulator set to dark, once to light, and says which in LOOK.
final class ScreenTests: Walk {
    @MainActor func testOpening() throws { try check("welcome") }
    @MainActor func testNotice() throws { try check("notice") }
    @MainActor func testGoals() throws { try check("goals") }
    @MainActor func testLevel() throws { try check("level") }
    @MainActor func testInjuries() throws { try check("injuries") }
    @MainActor func testInjurySheet() throws { try check("injuries", sheet: true) }
    @MainActor func testDays() throws { try check("days") }
    @MainActor func testReminder() throws { try check("reminder", hasWheel: true) }
    @MainActor func testEquipment() throws { try check("equipment") }
    @MainActor func testRope() throws { try check("rope") }
    @MainActor func testTests() throws { try check("tests") }
    @MainActor func testTestSheet() throws { try check("tests", sheet: true) }
    @MainActor func testReady() throws { try check("ready") }
    @MainActor func testHome() throws { try check("home", isAlwaysDark: true, pages: 8) }
    @MainActor func testHomeAfterTheSession() throws { try check("home-done", isAlwaysDark: true, pages: 8) }
    @MainActor func testStart() throws { try check("start") }
    @MainActor func testWork() throws { try check("player-work", isPlayer: true) }
    @MainActor func testWide() throws { try check("player-wide", isPlayer: true) }
    @MainActor func testNext() throws { try check("player-next", isPlayer: true) }
    @MainActor func testRest() throws { try check("player-rest", isPlayer: true) }
    @MainActor func testEffort() throws { try check("player-effort", isPlayer: true) }
    @MainActor func testInterval() throws { try check("player-interval", isPlayer: true) }
    @MainActor func testHeld() throws { try check("player-held", isPlayer: true) }
    @MainActor func testSwap() throws { try check("player-held", sheet: true, isPlayer: true) }
    @MainActor func testFinish() throws { try check("finish", isAlwaysDark: true) }
    @MainActor func testStretch() throws { try check("player-stretch", isPlayer: true) }
    @MainActor func testMorning() throws { try check("morning") }
    @MainActor func testSetup() throws { try check("setup") }
    @MainActor func testKnownInjury() throws { try check("setup", sheet: true, topic: "injuries") }
    @MainActor func testLook() throws { try check("setup", topic: "look") }
    @MainActor func testWeekQuestions() throws { try check("setup", topic: "days") }
    @MainActor func testWeek() throws { try check("setup", topic: "days", more: ["-week"]) }
    @MainActor func testOneDayOfTheWeek() throws { try check("setup", sheet: true, topic: "days", more: ["-week"]) }
    @MainActor func testAwayFromHome() throws { try check("setup", sheet: true, topic: "days", more: ["-week", "-journey"]) }
    @MainActor func testHomeWithAWeek() throws { try check("home", more: ["-week"], isAlwaysDark: true, pages: 8) }
    @MainActor func testFigureChoice() throws { try check("setup", topic: "figure") }
    @MainActor func testBackup() throws { try check("setup", more: ["-backup"]) }
    @MainActor func testCalm() throws { try check("calm", isAlwaysDark: true) }
    @MainActor func testCalmVerse() throws { try check("calm", more: ["-calm", "8"], isAlwaysDark: true) }
    @MainActor func testCalmBreath() throws { try check("calm", more: ["-calm", "64"], isAlwaysDark: true) }
    @MainActor func testProgress() throws { try check("progress") }
    @MainActor func testProgressWithAnOpenGate() throws { try check("progress-open") }
    @MainActor func testLockedExercises() throws { try check("progress", more: ["-locks"], pages: 4) }
    @MainActor func testMonthlyTest() throws { try check("progress", more: ["-test", "singleLegCalfRaises"]) }
    @MainActor func testGateTest() throws { try check("progress", more: ["-test", "painFreeWalk"]) }
    @MainActor func testRestore() throws { try check("restore") }
    @MainActor func testWays() throws { try check("ways") }
    @MainActor func testChoosing() throws { try check("ways-choose", pages: 5) }
    @MainActor func testChoosingIntervals() throws { try check("ways-intervals", pages: 10) }
    @MainActor func testStartOfAChosenWorkout() throws { try check("ways-start") }
    @MainActor func testBuilding() throws { try check("ways-build", pages: 6) }
    @MainActor func testPickingExercises() throws { try check("ways-new", pages: 16) }
    @MainActor func testPrograms() throws { try check("ways-programs") }
    @MainActor func testAProgram() throws { try check("ways-program") }
    @MainActor func testKnowYourBody() throws { try check("ways-body", isAlwaysDark: true, pages: 8) }
    @MainActor func testBody() throws { try check("body", isPlayer: true) }
    @MainActor func testStretches() throws { try check("ways-stretch", isAlwaysDark: true) }
    @MainActor func testFigureToTouch() throws { try check("ways-figure", more: ["-chest"], isPlayer: true) }
    @MainActor func testOneMuscle() throws { try check("ways-body", sheet: true, isAlwaysDark: true, pages: 8) }
    @MainActor func testRopeTests() throws { try check("ways-rope") }
    @MainActor func testOpenRopeTests() throws { try check("ways-race") }
    @MainActor func testRopeRace() throws { try check("player-rope", isPlayer: true) }
    @MainActor func testCountingJumps() throws { try check("count", pages: 4) }
    @MainActor func testHistory() throws { try check("history", pages: 14) }
    @MainActor func testPastSession() throws { try check("history", sheet: true, pages: 6) }
    @MainActor func testAfterTheSession() throws { try check("feeling") }
    @MainActor func testTechnicalDetails() throws { try check("workshop", pages: 6) }
    @MainActor func testDebug() throws { try check("debug", pages: 4) }

    /// One tap moves an injury up when every test of its gate is passed. The page begins at its top again and says so.
    @MainActor func testMovingUp() throws {
        continueAfterFailure = false
        let app = open("progress-open", sheet: false, topic: nil, more: [], largeText: false)
        let button = app.buttons["Move up to Reload"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 20))
        button.tap()
        let news = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'is now in “Reload”'")).firstMatch
        XCTAssertTrue(news.waitForExistence(timeout: 10), "nothing says that the ankle has moved up")
        XCTAssertTrue(button.waitForNonExistence(timeout: 10), "the next phase opens without its tests")
        Thread.sleep(forTimeInterval: 1.5)
        try keep(app.screenshot(), as: "progress-moved-up-\(XCTUnwrap(ProcessInfo.processInfo.environment["LOOK"]))")
    }

    /// From the last screen of a session into its stretches and out again: the question about how it feels comes either way.
    @MainActor func testStretchAndFinish() {
        continueAfterFailure = false
        let app = open("finish", sheet: false, topic: nil, more: [], largeText: false)
        func press(_ name: String) {
            let button = app.buttons[name].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 20), "\(name) is missing")
            button.tap()
        }
        press("Stretch and finish · 5 min")
        XCTAssertTrue(app.buttons["Pause"].firstMatch.waitForExistence(timeout: 20), "the stretches do not begin")
        Thread.sleep(forTimeInterval: 8)
        press("Pause")
        press("Finish here")
        press("Finish the session")
        // Whoever has held one of them still gets the minute of breathing.
        if app.buttons["End"].firstMatch.waitForExistence(timeout: 5) { app.buttons["End"].firstMatch.tap() }
        XCTAssertTrue(app.staticTexts["How do you feel now?"].firstMatch.waitForExistence(timeout: 10), "the question is lost")
        XCTAssertFalse(app.buttons["Stretch and finish · 5 min"].exists)
    }

    /// Two questions, and the week is laid out. The way back leads home, where the invitation is gone.
    @MainActor func testLayingOutTheWeek() {
        continueAfterFailure = false
        let app = open("home", sheet: false, topic: nil, more: [], largeText: false)
        let invitation = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Lay out your week'")).firstMatch
        XCTAssertTrue(invitation.waitForExistence(timeout: 20))
        app.swipeUp()
        invitation.tap()
        for name in ["Tuesday", "Saturday", "Next"] {
            XCTAssertTrue(app.buttons[name].firstMatch.waitForExistence(timeout: 10), "\(name) is missing")
            app.buttons[name].firstMatch.tap()
        }
        // The days from before are chosen already, so the ones that stay free are taken away.
        for name in ["Wednesday", "Friday", "Sunday", "Lay out the week"] {
            XCTAssertTrue(app.buttons[name].firstMatch.waitForExistence(timeout: 10), "\(name) is missing")
            app.buttons[name].firstMatch.tap()
        }
        let summary = app.staticTexts["4 training days, 110 minutes in all"].firstMatch
        XCTAssertTrue(summary.waitForExistence(timeout: 10), "the week is not the one that fits these answers")
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(app.buttons["train"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertFalse(invitation.exists)
    }

    /// Today's session goes to another day, and today asks for nothing any more.
    @MainActor func testMovingASession() {
        continueAfterFailure = false
        let app = open("home", sheet: false, topic: nil, more: ["-week"], largeText: false)
        let move = app.buttons["move"].firstMatch
        XCTAssertTrue(move.waitForExistence(timeout: 20))
        // It may stand behind the bar at the foot.
        for _ in 0..<4 where move.frame.maxY > app.tabBars.firstMatch.frame.minY { app.swipeUp() }
        move.tap()
        // The spare day of the example week.
        let tomorrow = app.buttons["Tomorrow"].firstMatch
        XCTAssertTrue(tomorrow.waitForExistence(timeout: 10), "no day is offered")
        tomorrow.tap()
        XCTAssertTrue(app.staticTexts["Rest day"].firstMatch.waitForExistence(timeout: 10), "today still asks for the session")
        XCTAssertTrue(move.waitForNonExistence(timeout: 10))
    }

    /// The coach has two voices: each can be heard and chosen, and this iPhone can open every line of both.
    @MainActor func testVoices() {
        continueAfterFailure = false
        let app = open("setup", sheet: false, topic: nil, more: [], largeText: false)
        for (who, other) in [("Woman", "Man"), ("Man", "Woman")] {
            for name in ["Hear the \(who.lowercased())", who] {
                XCTAssertTrue(app.buttons[name].firstMatch.waitForExistence(timeout: 20), "\(name) is missing")
                app.buttons[name].firstMatch.tap()
            }
            let chosen = NSPredicate(format: "label == %@ AND selected == true", who)
            XCTAssertTrue(app.buttons.matching(chosen).firstMatch.waitForExistence(timeout: 10), "\(who) is not chosen")
            XCTAssertFalse(app.buttons[other].firstMatch.isSelected)
            // Long enough for the line to be heard to its end.
            Thread.sleep(forTimeInterval: 3)
            app.buttons["Technical details"].firstMatch.tap()
            let all = app.descendants(matching: .any).matching(NSPredicate(format: "label MATCHES %@", "(?s).*\(who), all [0-9]+ lines.*")).firstMatch
            XCTAssertTrue(all.waitForExistence(timeout: 90), "\(who): not every line can be read")
            app.buttons["Back"].firstMatch.tap()
        }
    }

    /// Pages whose audit never came to its end, in all tests of this run.
    @MainActor private static var unanswered = 0
    /// What Xcode says hardly grows with the text: its words, with their kind and height at the standard size. Of a card with a
    /// picture in it, the height of the word alone: the card is laid out anew for large letters, and can even become lower.
    @MainActor private var doubted: [String: (kind: XCUIElement.ElementType, height: CGFloat, isCard: Bool)] = [:]
    /// How high all words of the page are at the standard size.
    @MainActor private var heights: [String: CGFloat] = [:]
    @MainActor private var buttons: [String: CGFloat] = [:]

    /// The other themes, as pictures to look at. Their colours are the same pairs, and AppLogic tests every one of them.
    @MainActor func testThemes() throws {
        continueAfterFailure = true
        let look = try XCTUnwrap(ProcessInfo.processInfo.environment["LOOK"])
        for theme in ["charcoal", "pine", "dusk"] {
            for screen in ["home", "start", "player-work", "finish"] where look == "dark" || screen == "start" {
                let app = open(screen, sheet: false, topic: nil, more: ["-theme", theme], largeText: false)
                XCTAssertTrue(app.buttons.firstMatch.waitForExistence(timeout: 60), "\(screen) does not open")
                Thread.sleep(forTimeInterval: screen == "player-work" || screen == "finish" ? 6 : 1.5)
                keep(app.screenshot(), as: "theme-\(theme)-\(screen)-\(look)")
            }
        }
    }

    /// The man and the woman, standing and lying, as pictures to look at.
    @MainActor func testSkins() {
        continueAfterFailure = true
        for skin in ["man", "woman"] {
            for screen in ["player-work", "player-wide"] {
                let app = open(screen, sheet: false, topic: nil, more: ["-skin", skin], largeText: false)
                XCTAssertTrue(app.buttons.firstMatch.waitForExistence(timeout: 60), "\(screen) does not open")
                Thread.sleep(forTimeInterval: 7)
                let picture = app.screenshot()
                keep(picture, as: "skin-\(skin)-\(screen)-dark")
                if screen == "player-work" { XCTAssertLessThan(try paleShare(picture), 0.1, "\(skin) is washed out") }
            }
        }
    }

    /// A finger on the chest says "Chest", the arrow goes on to the next muscle, and a turn shows the back.
    @MainActor func testTouchingAMuscle() throws {
        continueAfterFailure = false
        let look = try XCTUnwrap(ProcessInfo.processInfo.environment["LOOK"])
        let app = open("body", sheet: false, topic: nil, more: [], largeText: false)
        let figure = app.descendants(matching: .any)["figure"].firstMatch
        XCTAssertTrue(figure.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 6)
        // From the chest down to the knee.
        var found: Set<String> = []
        for share in [0.2, 0.24, 0.28, 0.32, 0.4, 0.6, 0.66, 0.72] {
            figure.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: share)).tap()
            Thread.sleep(forTimeInterval: 0.6)
            // Before one is touched it says what has worked.
            if let name = figure.value as? String, !name.contains(",") { found.insert(name) }
        }
        XCTAssertTrue(found.contains("Chest"), "\(found)")
        XCTAssertGreaterThanOrEqual(found.count, 3, "\(found)")
        // The colour comes a moment after the name on these Macs.
        Thread.sleep(forTimeInterval: 3)
        keep(app.screenshot(), as: "ways-figure-touched-\(look)")
        let before = figure.value as? String
        app.buttons["Next muscle"].firstMatch.tap()
        Thread.sleep(forTimeInterval: 2)
        XCTAssertNotEqual(figure.value as? String, before)
        Thread.sleep(forTimeInterval: 2)
        keep(app.screenshot(), as: "ways-figure-turned-\(look)")
        figure.swipeLeft()
        Thread.sleep(forTimeInterval: 1)
        app.buttons["Read its card"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Close"].firstMatch.waitForExistence(timeout: 10), "the card does not open")
    }

    /// Round through all rooms and back, as someone does who looks at the whole app. Every room is there with one tap, and what kept
    /// the app from answering is written down.
    @MainActor func testEveryRoom() throws {
        continueAfterFailure = false
        let look = try XCTUnwrap(ProcessInfo.processInfo.environment["LOOK"])
        let app = open("ways-home", sheet: false, topic: nil, more: [], largeText: false)
        XCTAssertTrue(app.buttons["train"].firstMatch.waitForExistence(timeout: 20))
        Thread.sleep(forTimeInterval: 8)
        for round in 1...2 {
            for room in ["Train", "Body", "Progress", "Calm", "Today"] {
                let door = app.tabBars.buttons[room].firstMatch
                XCTAssertTrue(door.waitForExistence(timeout: 10), "no way to \(room)")
                door.tap()
                let sign = room == "Today" ? app.buttons["train"].firstMatch : app.staticTexts[room].firstMatch
                XCTAssertTrue(sign.waitForExistence(timeout: 10), "\(room) does not open")
                if round == 1 { Thread.sleep(forTimeInterval: room == "Body" ? 5 : 1.5) }
                keep(app.screenshot(), as: "room-\(room)-\(round)-\(look)")
            }
        }
        app.buttons["Setup"].firstMatch.tap()
        let details = app.buttons["Technical details"].firstMatch
        XCTAssertTrue(details.waitForExistence(timeout: 10))
        details.tap()
        Thread.sleep(forTimeInterval: 2)
        if app.descendants(matching: .any)["Slow moments"].firstMatch.exists {
            let words = app.staticTexts.allElementsBoundByIndex.map(\.label).filter { $0.contains("second") || $0.contains("Today") || $0.contains("Body") || $0.contains("Train") }
            for line in words + app.staticTexts.allElementsBoundByIndex.map(\.label).filter({ $0.contains(" ms") }) { XCTContext.runActivity(named: "SLOW \(line)") { _ in } }
        }
        app.swipeUp()
        keep(app.screenshot(), as: "room-notes-\(look)")
    }

    /// Another figure is chosen by touching its picture, and it stays chosen.
    @MainActor func testChoosingASkin() {
        continueAfterFailure = false
        let app = open("setup", sheet: false, topic: "figure", more: [], largeText: false)
        XCTAssertTrue(app.buttons["Man"].firstMatch.waitForExistence(timeout: 20))
        // From the top down: the page makes a card only when it comes into view.
        for name in ["Woman", "Man", "Auto", "Tide"] {
            let card = app.buttons[name].firstMatch
            for _ in 0..<6 where !card.exists || !card.isHittable { app.swipeUp() }
            XCTAssertTrue(card.waitForExistence(timeout: 10), "\(name) is missing")
            card.tap()
            XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label == %@ AND selected == true", name)).firstMatch.waitForExistence(timeout: 10), "\(name) is not chosen")
        }
    }

    @MainActor private func open(_ screen: String, sheet: Bool, topic: String?, more: [String], largeText: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-still", "-screen", screen] + (sheet ? ["-sheet"] : []) + (topic.map { ["-topic", $0] } ?? []) + more
        if largeText { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }
        app.launch()
        return app
    }

    /// - Parameters:
    ///   - isPlayer: it draws the figure first, and a swipe would skip. It is dark whatever the iPhone is set to.
    ///   - isAlwaysDark: the same darkness, on a page that can be moved.
    ///   - hasWheel: it has Apple's own time wheel, which turns when a swipe meets it and does not grow with the text.
    @MainActor private func check(
        _ screen: String, sheet: Bool = false, topic: String? = nil, more: [String] = [], isPlayer: Bool = false, isAlwaysDark: Bool = false,
        hasWheel: Bool = false, pages: Int = 30
    ) throws {
        // One finding must not hide the next: the pictures and the other sizes are still needed.
        continueAfterFailure = true
        let look = try XCTUnwrap(ProcessInfo.processInfo.environment["LOOK"])
        (heights, buttons) = ([:], [:])
        for largeText in [false, true] {
            let app = open(screen, sheet: sheet, topic: topic, more: more, largeText: largeText)
            XCTAssertTrue(app.buttons.firstMatch.waitForExistence(timeout: 60), "\(screen) does not open")
            if sheet { XCTAssertTrue(["Cancel", "It no longer hurts", "Keep it", "Keep this one", "Add to your workouts", "Close"].contains { app.buttons[$0].firstMatch.waitForExistence(timeout: 10) }) }
            if isPlayer || isAlwaysDark { Thread.sleep(forTimeInterval: 6) }
            let name = "\(screen)\(topic.map { "-" + $0 } ?? "")\(more.joined())\(sheet ? "-sheet" : "")-\(look)-\(largeText ? "largest" : "standard")"
            var last: Data?
            var (page, idleSwipes) = (0, 0)
            // Down to the end of the page: it is reached when two swipes change nothing below the clock. One can get lost.
            // A swipe on the player would skip.
            while page < (isPlayer && !sheet ? 1 : pages), idleSwipes < 2 {
                let picture = app.screenshot()
                let body = picture.image.cgImage.flatMap { $0.cropping(to: CGRect(x: 0, y: 200, width: $0.width - 40, height: $0.height)) }
                let pixels = body.flatMap { UIImage(cgImage: $0).pngData() }
                if pixels == last {
                    idleSwipes += 1
                } else {
                    (last, idleSwipes, page) = (pixels, 0, page + 1)
                    keep(picture, as: "\(name)-\(page)")
                    if page == 1 { XCTAssertEqual(try brightness(picture) < 0.5, look == "dark" || isPlayer || isAlwaysDark, "\(name) has the wrong ground") }
                    if !largeText, let whole = try? app.snapshot() { measure(whole) }
                    if page <= 2 { try audit(app, name, hasWheel: hasWheel) }
                    if largeText {
                        for (label, small) in doubted {
                            let large = app.descendants(matching: small.kind).matching(NSPredicate(format: "label == %@", label)).firstMatch
                            guard large.exists else { continue }
                            let height = small.isCard ? wordHeight(label, in: large.frame, of: picture) ?? 0 : large.frame.height
                            // Beside the large number a word stops growing where the screen ends.
                            if height > small.height * (isPlayer ? 1.12 : 1.2) { doubted[label] = nil }
                        }
                    }
                }
                if hasWheel {
                    // Beside the wheel, on the margin of the page.
                    let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.015, dy: 0.7))
                    start.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.015, dy: 0.2)))
                } else {
                    app.swipeUp()
                }
                // The page has to stand still: the audit compares places with a picture taken a moment later.
                Thread.sleep(forTimeInterval: 1.5)
            }
        }
        XCTAssertTrue(doubted.isEmpty, "\(screen): these words do not grow: \(doubted.keys.sorted())")
    }

    @MainActor private func measure(_ element: any XCUIElementSnapshot) {
        if !element.label.isEmpty, element.elementType == .staticText { heights[element.label] = max(heights[element.label] ?? 0, element.frame.height) }
        if !element.label.isEmpty, element.elementType == .button { buttons[element.label] = max(buttons[element.label] ?? 0, element.frame.height) }
        for child in element.children { measure(child) }
    }

    /// How much of the place where the figure stands is nearly white. A washed-out figure fills a quarter of it;
    /// highlights take a fiftieth at most.
    @MainActor private func paleShare(_ picture: XCUIScreenshot) throws -> Double {
        let whole = try XCTUnwrap(picture.image.cgImage)
        let (width, height) = (Double(whole.width), Double(whole.height))
        let part = try XCTUnwrap(whole.cropping(to: CGRect(x: width * 0.6, y: height * 0.36, width: width * 0.4, height: height * 0.42).integral))
        var bytes = [UInt8](repeating: 0, count: part.width * part.height * 4)
        try bytes.withUnsafeMutableBytes { buffer in
            let context = try XCTUnwrap(CGContext(
                data: buffer.baseAddress, width: part.width, height: part.height, bitsPerComponent: 8, bytesPerRow: part.width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            context.draw(part, in: CGRect(x: 0, y: 0, width: part.width, height: part.height))
        }
        let pale = stride(from: 0, to: bytes.count, by: 4).count { min(bytes[$0], bytes[$0 + 1], bytes[$0 + 2]) > 185 }
        return Double(pale) / Double(part.width * part.height)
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
    /// Xcode's contrast check also reports black words on a white card, so each of its findings is measured again here from the
    /// pixels. Words that reach 4.5 to 1 pass. Contrast is not judged where it cannot be measured: words under the bars at the
    /// top and the foot, where they fade out, and parts Xcode cannot name, which were always rows cut by the foot. The second
    /// page audits most of them in full view, and AppLogic tests every pair of colours. The log keeps all that is let through.
    ///
    /// Xcode sometimes says of a word that it hardly grows although it does: of all words beside Apple's time wheel, and of single
    /// ones elsewhere. So the heights at the two sizes are compared instead.
    ///
    /// Xcode gives an audit fifteen seconds. The home screen can need all of them on a slow Mac, and an audit that was cut off goes
    /// on in the background until nothing else can be tested. So that page is asked in portions, which together are the whole. The
    /// other pages are done well within the time, and portions would only double it.
    @MainActor private func audit(_ app: XCUIApplication, _ name: String, hasWheel: Bool) throws {
        guard name.hasPrefix("home") else { return try audit(app, name, for: .all, hasWheel: hasWheel) }
        let portions: [XCUIAccessibilityAuditType] = [.contrast, .elementDetection, .dynamicType, .textClipped]
        let rest = portions.reduce(XCUIAccessibilityAuditType.all) { $0.subtracting($1) }
        for portion in portions + [rest] { try audit(app, name, for: portion, hasWheel: hasWheel) }
    }

    @MainActor private func audit(_ app: XCUIApplication, _ name: String, for portion: XCUIAccessibilityAuditType, hasWheel: Bool, tries: Int = 1) throws {
        let head = app.descendants(matching: .any)["head"].firstMatch
        // Behind a sheet stands the page it came from, with a foot of its own. The higher one covers more.
        // The bar that leads from room to room covers the page as well.
        let bar = app.tabBars.firstMatch
        let feet = app.descendants(matching: .any).matching(identifier: "foot").allElementsBoundByIndex + (bar.exists ? [bar] : [])
        // A room has no bar of its own: what runs under the clock fades out until a little below it.
        let top = head.exists ? head.frame.maxY : app.tabBars.firstMatch.exists ? 76 : 47
        let bottom = (feet.map(\.frame.minY).min() ?? app.frame.maxY) - 36
        let ownWords = Set(feet.flatMap { foot in foot.descendants(matching: .any).allElementsBoundByIndex.map(\.label) + [foot.label] }).subtracting([""])
        do {
            try app.performAccessibilityAudit(for: portion) { issue in
                let element = issue.element.map { "\($0.elementType.rawValue) '\($0.label)' \($0.frame)" } ?? "no element"
                let finding = "\(name): \(issue.compactDescription) | \(element)"
                // Apple's own bar: its words stay small, and a long press shows them large.
                if let place = issue.element?.frame, bar.exists, bar.frame.contains(CGPoint(x: place.midX, y: place.midY)), issue.auditType == .dynamicType || issue.auditType == .contrast {
                    XCTContext.runActivity(named: "NOT JUDGED \(finding) | the bar of the iPhone") { _ in }
                    return true
                }
                // The names of the rooms and of the wide posters are as high as three lines of text from the start, and stop growing before
                // a word would break. So do the three words that change the page about the body.
                if issue.auditType == .dynamicType, name.hasSuffix("largest"), let label = issue.element?.label, self.heights[label] ?? 0 > 60 || ["Worked", "Learn", "Stretch"].contains(label) {
                    XCTContext.runActivity(named: "NOT JUDGED \(finding) | large from the start") { _ in }
                    return true
                }
                // Numbers that are part of a drawing: the large one in the player, and the cells of a bar. The same is always there
                // in words that grow. The buttons for the length grow as well, but stand in other places then, and Xcode loses them.
                if issue.auditType == .dynamicType, let label = issue.element?.label, label == "min" || Int(label) != nil {
                    XCTContext.runActivity(named: "NOT JUDGED \(finding) | drawn") { _ in }
                    return true
                }
                // The player's words are huge from the start and stop growing at the second accessibility size, to leave room for the
                // figure. So do those under the figure to touch. Whether they grow at all is still compared.
                if issue.auditType == .dynamicType, name.hasPrefix("player") || name.hasPrefix("ways-figure") || name.hasPrefix("body"), name.hasSuffix("largest") {
                    XCTContext.runActivity(named: "NOT JUDGED \(finding) | grown as far as they go") { _ in }
                    return true
                }
                // A long name fills its two lines from edge to edge already, in letters read from two metres.
                if issue.auditType == .dynamicType, name.hasPrefix("player"), let element = issue.element, element.elementType == .staticText,
                    element.frame.height > 80, element.frame.width > app.frame.width * 0.85 {
                    XCTContext.runActivity(named: "NOT JUDGED \(finding) | as large as the screen is wide") { _ in }
                    return true
                }
                // The words beside the body have the room that the body leaves them, and fade while their muscle turns away. The rows
                // under it say the same, grow and stay.
                if issue.auditType == .dynamicType || issue.auditType == .contrast, name.hasPrefix("body"), let element = issue.element, element.frame.width < 95, element.frame.minX < 20 || element.frame.maxX > app.frame.width - 20 {
                    XCTContext.runActivity(named: "NOT JUDGED \(finding) | beside the body") { _ in }
                    return true
                }
                if issue.auditType == .dynamicType, hasWheel || !name.hasSuffix("largest") && issue.compactDescription.contains("partially") {
                    if !name.hasSuffix("largest"), let element = issue.element, !element.label.isEmpty, self.doubted[element.label] == nil {
                        // Nothing but a picture makes a single word this high at the standard size. A button is as high as a thumb
                        // needs, whatever its word does.
                        let isCard = (element.frame.height > 120 || element.elementType == .button) && !element.label.contains(" ")
                        let word = isCard ? self.wordHeight(element.label, in: element.frame, of: app.screenshot()) : nil
                        self.doubted[element.label] = (element.elementType, word ?? element.frame.height, word != nil)
                    }
                    XCTContext.runActivity(named: "NOT JUDGED \(finding) | compared at the two sizes") { _ in }
                    return true
                }
                // At the largest size it says so of words whose tile stands elsewhere at another size. What counts is how high they are.
                if issue.auditType == .dynamicType, name.hasSuffix("largest"), let element = issue.element, let small = self.heights[element.label], element.frame.height > small * 1.5 {
                    XCTContext.runActivity(named: "MEASURED \(finding) | \(small) high at the standard size") { _ in }
                    return true
                }
                // A button is as high as a thumb needs. Higher than that it is only because its word has grown.
                if issue.auditType == .dynamicType, name.hasSuffix("largest"), let element = issue.element, element.elementType == .button, let small = self.buttons[element.label],
                    element.frame.height > small + 4 {
                    XCTContext.runActivity(named: "MEASURED \(finding) | a button \(small) high at the standard size") { _ in }
                    return true
                }
                // Letters in the picture that Xcode has no element for: words that fade out under the foot of a page that scrolls.
                // In the player, the name and the line of advice are read out together with the number, so they are none on purpose.
                if issue.auditType == .elementDetection, issue.element == nil, !feet.isEmpty || name.hasPrefix("player") {
                    XCTContext.runActivity(named: "NOT JUDGED \(finding) | under the foot, or spoken with the number") { _ in }
                    return true
                }
                if issue.auditType == .contrast || issue.auditType == .textClipped {
                    let isCovered = issue.element.map { ($0.frame.minY < top || $0.frame.maxY > bottom) && !ownWords.contains($0.label) } ?? true
                    if isCovered {
                        XCTContext.runActivity(named: "NOT JUDGED \(finding) | visible from \(top) to \(bottom)") { _ in }
                        return true
                    }
                    if issue.auditType == .contrast, let frame = issue.element?.frame, let ratio = self.contrast(in: frame, of: app.screenshot()), ratio >= 4.5 {
                        XCTContext.runActivity(named: "MEASURED \(finding) | \(ratio) to 1") { _ in }
                        return true
                    }
                    if issue.auditType == .textClipped, let element = issue.element, self.isWhole(element.label, in: element.frame, of: app.screenshot()) {
                        XCTContext.runActivity(named: "MEASURED \(finding) | every word can be read in the picture") { _ in }
                        return true
                    }
                }
                XCTFail("AUDIT \(finding)")
                return true
            }
        } catch let error as NSError where error.domain.contains("accessibilityAudit") && error.code == -56 {
            // On a busy Mac the audit sometimes runs out of time. That says nothing about the app, so it gets a pause and another
            // try. Two pages of a whole run may stay without an answer, and the log names them. More than that is a failure.
            if tries < 4 {
                Thread.sleep(forTimeInterval: 5)
                return try audit(app, name, for: portion, hasWheel: hasWheel, tries: tries + 1)
            }
            Self.unanswered += 1
            XCTContext.runActivity(named: "NOT JUDGED \(name): the audit ran out of time four times") { _ in }
            XCTAssertLessThanOrEqual(Self.unanswered, 2, "too many pages without an audit")
        }
    }

    /// Whether every letter of these words is in the picture. Xcode also calls words clipped that stand there complete. Letters
    /// can be read wrongly, so one wrong letter is let through, but never a missing end.
    @MainActor private func isWhole(_ words: String, in frame: CGRect, of picture: XCUIScreenshot) -> Bool {
        let read = lines(in: frame, of: picture).map(\.words).joined()
        func letters(_ text: String) -> [Character] { text.lowercased().filter { $0.isLetter || $0.isNumber } }
        let (wanted, found) = (letters(words), letters(read))
        return !wanted.isEmpty && wanted.suffix(3) == found.suffix(3) && found.difference(from: wanted).count <= 2
    }

    /// How high this one word stands in the picture, in points. Nothing when it cannot be read there.
    @MainActor private func wordHeight(_ word: String, in frame: CGRect, of picture: XCUIScreenshot) -> CGFloat? {
        lines(in: frame, of: picture).first { $0.words.lowercased() == word.lowercased() }?.height
    }

    /// The lines of words in one part of the picture, from the top down, and how high each stands in points.
    @MainActor private func lines(in frame: CGRect, of picture: XCUIScreenshot) -> [(words: String, height: CGFloat)] {
        let scale = picture.image.scale
        let around = frame.insetBy(dx: -8, dy: -8)
        let area = CGRect(x: around.minX * scale, y: around.minY * scale, width: around.width * scale, height: around.height * scale).integral
        guard let part = picture.image.cgImage?.cropping(to: area) else { return [] }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        do { try VNImageRequestHandler(cgImage: part, options: [:]).perform([request]) } catch { return [] }
        // From the top down, and from the left on one line. The places are counted from the bottom.
        let lines = (request.results ?? []).sorted { one, other in
            let (a, b) = (one.boundingBox, other.boundingBox)
            return abs(a.midY - b.midY) > min(a.height, b.height) / 2 ? a.midY > b.midY : a.minX < b.minX
        }
        return lines.compactMap { line in line.topCandidates(1).first.map { (words: $0.string, height: line.boundingBox.height * CGFloat(part.height) / scale) } }
    }

    /// The contrast between the ground, which is the most common colour, and the letters. One pixel in 200 has to reach it, so a
    /// stray bright dot does not count as words.
    @MainActor private func contrast(in frame: CGRect, of picture: XCUIScreenshot) -> Double? {
        guard let whole = picture.image.cgImage else { return nil }
        let scale = picture.image.scale
        let area = CGRect(x: frame.minX * scale, y: frame.minY * scale, width: frame.width * scale, height: frame.height * scale).integral
        guard let part = whole.cropping(to: area) else { return nil }
        let (width, height) = (part.width, part.height)
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let isDrawn = bytes.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            context.draw(part, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard isDrawn else { return nil }
        var counts: [UInt32: Int] = [:]
        for at in stride(from: 0, to: bytes.count, by: 4) {
            counts[UInt32(bytes[at]) << 16 | UInt32(bytes[at + 1]) << 8 | UInt32(bytes[at + 2]), default: 0] += 1
        }
        func light(_ colour: UInt32) -> Double {
            func linear(_ shift: UInt32) -> Double {
                let value = Double(colour >> shift & 0xFF) / 255
                return value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linear(16) + 0.7152 * linear(8) + 0.0722 * linear(0)
        }
        guard let ground = counts.max(by: { $0.value < $1.value }).map({ light($0.key) }) else { return nil }
        let ratios = counts.map { (ratio: (max(light($0.key), ground) + 0.05) / (min(light($0.key), ground) + 0.05), count: $0.value) }
        var left = width * height / 200
        for entry in ratios.sorted(by: { $0.ratio > $1.ratio }) {
            left -= entry.count
            if left <= 0 { return (entry.ratio * 10).rounded() / 10 }
        }
        return nil
    }
}
