import Core
import Figure
import Foundation
import Synchronization
import Testing

@testable import AppLogic

@Suite struct PlayerTests {
    let engine = Setup.engine

    /// The fastest an exercise moves by itself, in metres a second.
    private static func ownSpeed(_ item: WorkItem) -> Double {
        if let known = speeds.withLock({ $0[item.exerciseID] }) { return known }
        let poses = stride(from: 0, to: Motions.loopSeconds(item.exerciseID, tempo: item.tempo), by: 1.0 / 30)
            .compactMap { Motions.stance(item.exerciseID, tempo: item.tempo, at: $0)?.solved() }
        let speed = zip(poses, poses.dropFirst()).map { $0.distance(to: $1) * 30 }.max() ?? 0
        speeds.withLock { $0[item.exerciseID] = speed }
        return speed
    }
    private static let speeds = Mutex<[String: Double]>([:])

    /// Through whole sessions, picture by picture: the figure never jumps, never sinks into the floor, and always knows what to do.
    @Test(arguments: [0, 3, 6, 8, 9, 14, 17]) func theFigureNeverJumps(number: Int) {
        let (name, session) = Runs.all[number % Runs.all.count]
        var run = Runs.run(session)
        var director = FigureDirector(library: engine.library)
        var last: FigureShot?
        var fastest = 0.0
        var random = SeededRandomForTests(UInt64(number) &+ 5)
        let step = 1.0 / 30
        var pictures = 0
        while !run.isFinished {
            run.advance(by: step)
            // Now and then the user stops, goes on, skips or turns the figure.
            switch random.next(1_500) {
            case 0: run.skip()
            case 1: run.hold(.user, at: Setup.now)
            case 2: run.skipExercise()
            default: break
            }
            if run.state == .held, random.next(60) == 0 { run.goOnNow(at: Setup.now) }
            let shot = director.shot(of: run, after: step, isTurned: random.next(400) < 40)
            pictures += 1
            if let last {
                let speed = shot.pose.moved(by: -shot.ground + last.ground).distance(to: last.pose) / step
                fastest = max(fastest, speed)
                #expect(speed < 5 + 1.15 * PlayerTests.ownSpeed(run.item), "\(name): \(run.item.exerciseID) at \(run.elapsed) of \(run.step.kind) moves at \(speed) m/s")
                #expect(abs(shot.angle - last.angle) < 14 && shot.centre.distance(to: last.centre) < 0.12 && abs(shot.width - last.width) < 0.12 && abs(shot.height - last.height) < 0.12)
            }
            #expect(shot.pose.lowest > -0.012, "\(name): \(run.item.exerciseID) at \(run.elapsed) of \(run.step.kind) is \(shot.pose.lowest) under the floor")
            #expect(shot.heat.values.allSatisfy { (0...1).contains($0) } && shot.props.allSatisfy { (0...1).contains($0.opacity) } && shot.width > 0.1 && shot.height > 0.1)
            last = shot
        }
        #expect(pictures > 100 && fastest > 0.5)
    }

    /// In a mirror: when the user's left side works, the camera stands on the side of the limb that works, and it is on the left of
    /// the screen from the front.
    @Test func theLeftSideOfTheUserIsOnTheLeftOfTheScreen() throws {
        let exercise = try #require(engine.library["single-leg-calf-raise"])
        let item = WorkItem.example(exercise.id, engine: engine, dose: Dose(sets: 2, amount: 6, unit: .reps))
        let after = WorkItem.example("goblet-squat", engine: engine, dose: Dose(sets: 1, amount: 6, unit: .reps))
        var run = Runs.run(Session.example([item, after]))
        var director = FigureDirector(library: engine.library)
        Runs.go(&run) { $0.step.kind.isWork && $0.elapsed > 2 }
        #expect(run.step.side == .left)
        var shot = director.shot(of: run, after: 1)
        for _ in 0..<200 { shot = director.shot(of: run, after: 0.05) }
        // Seen from the front, the figure's right is on the left of the screen.
        #expect(shot.pose.planted.allSatisfy { $0.part == .foot(.right) || $0.part == .toes(.right) || $0.part == .hand(.left) || $0.part == .hand(.right) } && !shot.pose.planted.isEmpty)
        #expect(shot.angle < 0)
        Runs.go(&run) { $0.step.kind.isWork && $0.step.side == .right && $0.elapsed > 2 }
        for _ in 0..<200 { shot = director.shot(of: run, after: 0.05) }
        #expect(shot.angle > 0 && shot.pose.planted.contains { $0.part == .foot(.left) || $0.part == .toes(.left) })
        let turned = (0..<200).reduce(shot) { _, _ in director.shot(of: run, after: 0.05, isTurned: true) }
        #expect(abs(abs(turned.angle - shot.angle) - 70) < 1)

        // A finger walks round it and the picture stays where it was left, with the whole figure in it.
        for _ in 0..<50 {
            director.drag(by: -10)
            shot = director.shot(of: run, after: 1.0 / 60, isTurned: true)
        }
        #expect(abs(shot.angle - turned.angle - 225) < 1)
        shot = (0..<200).reduce(shot) { _, _ in director.shot(of: run, after: 0.05, isTurned: true) }
        #expect(abs(shot.angle - turned.angle - 225) < 1 && shot.width > 0.2 && shot.height > 0.2)
        // A tap brings the best side back by the shorter way, and so does the next exercise.
        shot = (0..<200).reduce(shot) { _, _ in director.shot(of: run, after: 0.05) }
        let best = turned.angle.magnitude > 45 ? 8.0 : 78
        #expect(abs((shot.angle - best).remainder(dividingBy: 360)) < 1)
        director.drag(by: 200)
        let id = run.item.exerciseID
        Runs.go(&run) { $0.item.exerciseID != id && $0.step.kind.isWork }
        for _ in 0..<200 { shot = director.shot(of: run, after: 0.05) }
        #expect(!run.isFinished)
        let view = Motions[run.item.exerciseID]!.view
        #expect([view.angle, -view.angle].contains { abs((shot.angle - $0).remainder(dividingBy: 360)) < 1 })
    }

    /// The figure and the voice follow one clock: when a rep is counted, the figure stands at the end of the effort.
    @Test func theFigureIsAtTheTopWhenTheRepIsCounted() {
        for (_, session) in Runs.all.prefix(12) {
            var run = Runs.run(session)
            var reps = 0
            while !run.isFinished {
                let before = run
                run.advance(by: 1.0 / 60)
                guard before.index == run.index, run.step.kind.isWork, run.item.dose.unit == .reps, run.doneNow > before.doneNow, let light = TempoLight(run) else { continue }
                reps += 1
                #expect(light.height > 0.93, "\(run.item.exerciseID) counts at \(light.height)")
            }
            #expect(reps > 0 || session.items.allSatisfy { $0.dose.unit != .reps })
        }
    }

    /// No moment without words, no number that runs backwards, and never the wrong count.
    @Test func theScreenAlwaysSaysWhatMatters() {
        for (name, session) in Runs.all {
            var run = Runs.run(session)
            var last: PlayerWords?
            var changes = 0
            while !run.isFinished {
                let words = PlayerWords(run, engine: engine)
                #expect(!words.beside.isEmpty && (words.mode == .work) == words.beside.hasPrefix(words.unit), "\(name): \(words.beside)")
                if words != last { changes += 1 }
                #expect(!words.title.isEmpty && !words.label.isEmpty && !words.timeLeft.isEmpty, "\(name)")
                #expect(words.isInterval == (run.session.blocks[run.step.place.block].interval != nil))
                if run.step.kind.isWork, run.item.dose.unit != .seconds {
                    #expect(words.number == run.doneNow && words.unit.hasPrefix("of \(run.item.dose.amount)") && !words.isLastSeconds)
                } else {
                    #expect(words.number == Int(run.remaining.rounded(.up)) && words.isLastSeconds == (run.remaining <= 3))
                }
                if words.mode == .work { #expect(words.side == nil || run.item.sides == 2) }
                last = words
                run.advance(by: 0.25)
            }
            #expect(PlayerWords(run, engine: engine).mode == .finished)
            #expect(changes > 40, "\(name)")
        }
    }

    @Test func aStopSaysWhy() {
        var run = Runs.run(Runs.all[1].session)
        Runs.go(&run) { $0.step.kind.isWork && $0.elapsed > 4 }
        run.hold(.user, at: Setup.now)
        #expect(PlayerWords(run, engine: engine).label == "Paused")
        run.hold(.headphones, at: Setup.now)
        #expect(PlayerWords(run, engine: engine).label == "Headphones disconnected")
        run.hold(.call, at: Setup.now)
        let words = PlayerWords(run, engine: engine)
        #expect(words.mode == .held && words.label == "Another app is using the sound" && TempoLight(run) == nil)
        run.goOnNow(at: Setup.now)
        let counting = PlayerWords(run, engine: engine)
        #expect(counting.mode == .countingIn && counting.number == 5 && counting.isLastSeconds && !counting.spoken.isEmpty)
    }

    // MARK: Before and after

    @Test func painIsAskedAndNeverAssumed() throws {
        let record = Runs.record()
        var start = SessionStart(for: record)
        #expect(start.form.joints == [.leftAnkle] && !start.form.isAnswered && start.length == .standard && start.form.checkIn.painByRegion.isEmpty)
        start.form.answer(.leftAnkle, 12)
        #expect(start.form.isAnswered && start.form.pain[.leftAnkle] == 10)
        #expect(start.make(for: record, engine: engine, now: Setup.now, timeZone: Setup.utc).advice != nil, "bad pain brings the advice")
        start.isGentle = true
        #expect(start.make(for: record, engine: engine, now: Setup.now, timeZone: Setup.utc).session.style == .mobilityOnly)
        start.form.ask(about: .rightKnee)
        #expect(!start.form.isAnswered && start.form.mayDrop(.rightKnee) && !start.form.mayDrop(.leftAnkle))
        start.form.drop(.rightKnee)
        start.form.drop(.leftAnkle)
        #expect(start.form.joints == [.leftAnkle] && start.form.isAnswered, "an injured joint cannot be taken out")
        start.form.answer(.rightKnee, 4)

        var state = AppState(settings: AppSettings(), record: record)
        start.form.answer(.leftAnkle, 0)
        start.isGentle = false
        start.length = .short
        let made = start.make(for: record, engine: engine, now: Setup.now, timeZone: Setup.utc)
        let begun = state.begin(made, engine: engine, at: Setup.now)
        let run = try #require(begun)
        #expect(state.run == run && state.record.plan == made.plan && state.record.sessions.isEmpty)
        #expect(!SessionStart.tools(for: made.session, library: engine.library).contains(.none))
        #expect((2...4).contains(SessionStart.highlights(of: made.session, library: engine.library).count))

        var done = run
        Runs.go(&done)
        #expect(done.isWorthSaving(since: run) && !done.isWorthSaving(since: done))
        state.keep(done)
        let summary = SessionSummary(done.session, history: state.record.sessions, engine: engine)
        #expect(summary.title == "Forged" && (13...16).contains(summary.minutes) && summary.sets > 5 && summary.size == "\(summary.minutes) min · \(summary.sets) sets")
        #expect(SessionStart(for: state.record).length == .short, "it offers what was used last")
        // Afterwards it asks again about everything that hurt before.
        #expect(CheckInForm(for: state.record, after: [done.session.id]).joints == [.leftAnkle, .rightKnee].sorted())
        #expect((1...5).map(CheckInForm.word(forEnergy:)) == ["Very low", "Low", "Normal", "Good", "Full"])
        var short = run
        Runs.go(&short) { $0.activeSeconds > 60 }
        short.finishHere()
        #expect(SessionSummary(short.session, history: [], engine: engine).title == "Saved")
    }

    /// The last picture: it stands still, the whole of it is in the frame, and only what worked today glows.
    @Test func theFigureStillGlowsAtTheEnd() throws {
        let items = [WorkItem.example("squat", engine: engine, dose: Dose(sets: 3, amount: 6, unit: .reps)), .example("push-up", engine: engine, dose: Dose(sets: 1, amount: 6, unit: .reps))]
        var run = Runs.run(Session.example(items))
        var director = FigureDirector(library: engine.library)
        Runs.go(&run)
        #expect(run.isFinished)
        var shot = director.shot(of: run, after: 0)
        for _ in 0..<200 { shot = director.shot(of: run, after: 0.05) }
        let (squat, push) = try (#require(engine.library["squat"]).muscles, #require(engine.library["push-up"]).muscles)
        let known = Set(squat.primary + squat.secondary + push.primary + push.secondary)
        #expect(shot.heat.allSatisfy { ($0.value > 0.2) == known.contains($0.key) })
        let (legs, arms) = try (#require(squat.primary.compactMap { shot.heat[$0] }.max()), #require(push.primary.compactMap { shot.heat[$0] }.max()))
        #expect(legs > arms && legs > 0.85 && shot.props.isEmpty)
        #expect((0.9...1.05).contains(shot.height) && shot.width < 0.45 && shot.pose.lowest > -0.012)
    }

    /// One true sentence about what was done, for every session, and none when nothing was.
    @Test func theEndNamesTheWorkThatWasDone() throws {
        func item(_ id: String, _ dose: Dose, done: [Int]) -> WorkItem {
            var item = WorkItem.example(id, engine: engine, dose: dose)
            item.performed = done.map { SetResult(amount: $0, atTempo: true) }
            return item
        }
        func deed(_ items: [WorkItem]) -> String? { SessionSummary(Session.example(items), history: [], engine: engine).deed }
        let raise = Dose(sets: 3, amount: 10, unit: .reps), hold = Dose(sets: 3, amount: 45, unit: .seconds)
        let calf = item("single-leg-calf-raise", raise, done: [10, 10, 8])
        let name = try #require(engine.library["single-leg-calf-raise"]).name
        #expect(calf.sides == 2 && deed([calf]) == "28 reps of \(PlayerWords.parts(of: name).title) on each side")
        let floor = try #require(engine.library.exercises.first { $0.sides == 1 && $0.track == .strength })
        #expect(deed([item(floor.id, hold, done: [45, 45, 45]), item(calf.exerciseID, raise, done: [1])]) == "2 minutes 15 seconds of \(PlayerWords.parts(of: floor.name).title)")
        #expect(deed([item(floor.id, hold, done: [60, 60])])?.hasPrefix("2 minutes of ") == true && deed([item(floor.id, hold, done: [1])])?.hasPrefix("1 second of ") == true)
        #expect(deed([item(floor.id, hold, done: []), item(calf.exerciseID, raise, done: [0])]) == nil)
        for (name, session) in Runs.all {
            var run = Runs.run(session)
            #expect(SessionSummary(run.session, history: [], engine: engine).deed == nil)
            Runs.go(&run)
            #expect(SessionSummary(run.session, history: [run.session], engine: engine).deed != nil, "\(name)")
        }
        #expect(PlayerWords.parts(of: "Single-Leg Balance (Eyes Closed)") == ("Single-Leg Balance", "Eyes Closed"))
        #expect(PlayerWords.parts(of: "Push-Up") == ("Push-Up", nil))
    }

    /// Better than last time comes first, then something new, then the hardest. A drill is never named when there was real work.
    @Test func theEndNamesWhatMeansMost() throws {
        func item(_ id: String, _ amounts: [Int], _ unit: Dose.Unit = .reps) -> WorkItem {
            var item = WorkItem.example(id, engine: engine, dose: Dose(sets: amounts.count, amount: amounts.max() ?? 1, unit: unit))
            item.performed = amounts.map { SetResult(amount: $0, atTempo: true) }
            return item
        }
        func session(_ blocks: [(Block.Kind, [WorkItem])], day: Int) -> Session {
            var session = Session.example([])
            session.id = UUID()
            session.blocks = blocks.map { Block(kind: $0.0, items: $0.1) }
            session.date = Setup.now.addingTimeInterval(Double(day) * 86_400)
            return session
        }
        func deed(_ today: Session, _ history: [Session]) -> String? { SessionSummary(today, history: history + [today], engine: engine).deed }
        let drill = item("rope-handle-rhythm", [40, 40, 40, 40], .seconds), warmUp = item("ankle-rocks", [10, 10, 10])
        let row = item("dumbbell-row", [8, 8]), press = item("dumbbell-floor-press", [10, 10, 10])

        // The hardest, whatever has more sets. On the first day nothing is called new.
        let first = session([(.warmUp, [warmUp]), (.spring, [drill]), (.core, [press, row])], day: 0)
        #expect(deed(first, []) == "16 reps of One-Arm Dumbbell Row on each side")
        // Nothing better and nothing new: again the hardest.
        let same = session([(.warmUp, [warmUp]), (.spring, [drill]), (.core, [press, row])], day: 2)
        #expect(deed(same, [first]) == "16 reps of One-Arm Dumbbell Row on each side")
        // Something new, and the hardest of it.
        let new = session([(.spring, [drill]), (.core, [press, row, item("split-squat-full", [6, 6]), item("hip-thrust", [12])])], day: 4)
        #expect(deed(new, [first, same]) == "For the first time: Split Squat (Full Depth), 12 reps on each side")
        // Better than last time, though something harder is new.
        let better = session([(.core, [item("dumbbell-floor-press", [12, 11]), row, item("split-squat-full", [6, 6])])], day: 6)
        #expect(deed(better, [first, same]) == "One-Arm Floor Press: 12 reps in a set, 2 more than last time")
        // Compared with the last time it was done, not with the best ever, and one more set counts as well.
        let more = session([(.core, [item("dumbbell-floor-press", [12, 12, 12])])], day: 8)
        #expect(deed(more, [first, better]) == "One-Arm Floor Press: 3 sets, 1 more than last time")
        #expect(deed(session([(.core, [item("dumbbell-floor-press", [11, 11])])], day: 9), [first, better]) == "22 reps of One-Arm Floor Press on each side")
        // Only drills and warm-up: then they are what was done. More of a drill is not progress.
        let easy = session([(.warmUp, [warmUp]), (.spring, [drill])], day: 1)
        #expect(deed(session([(.warmUp, [item("ankle-rocks", [20])]), (.spring, [drill])], day: 3), [easy])?.contains("last time") == false)
    }

    /// A rest says "Next" exactly when another exercise comes, and the words beside the number say what to do.
    @Test func aRestSaysWhenAnotherExerciseComes() {
        var (new, same) = (0, 0)
        for (name, session) in Runs.all {
            var run = Runs.run(session)
            var last: String?
            while !run.isFinished {
                let words = PlayerWords(run, engine: engine)
                if words.mode == .rest {
                    #expect(words.isNew == (last != nil && last != run.item.exerciseID) && words.beside == "Rest", "\(name)")
                    #expect(words.spoken.hasPrefix("Rest, ") && words.spoken.contains("Next: \(words.title)") == words.isNew && !words.label.contains("Rest"))
                    if run.step.kind == .transition, let line = words.line {
                        #expect(line.first?.isNumber == true && ["reps", " rep", " s", "second", "landings", " × "].contains { line.contains($0) }, "\(line)")
                    }
                    if words.isNew { new += 1 } else { same += 1 }
                } else {
                    #expect(!words.isNew)
                }
                if run.step.kind.isWork { last = run.item.exerciseID }
                run.advance(by: 0.5)
            }
        }
        #expect(new > 20 && same > 20)
    }

    /// On an iPhone 12 the figure stands where it is largest, or nearly so.
    @Test func theFigureStandsWhereItIsLargest() {
        var beside = 0
        for exercise in engine.library.exercises {
            guard let motion = Motions[exercise.id] else { continue }
            let framing = Framing(exercise.id, tempo: exercise.tempo, angle: motion.view.angle)
            let (above, right) = (min(390 / framing.width, 312 / framing.height), min(194 / framing.width, 480 / framing.height))
            #expect((framing.isUpright ? right : above) > max(above, right) * 0.9, "\(exercise.id)")
            if framing.isUpright { beside += 1 }
        }
        #expect(beside > 30)
    }

    /// Saved often enough that a crash costs seconds, and never at every picture.
    @Test func itIsSavedAtEverySetAndEveryTenSeconds() {
        var run = Runs.run(Runs.all[1].session)
        var saved = run
        var writes = 0
        while !run.isFinished {
            run.advance(by: 1.0 / 20)
            if run.isWorthSaving(since: saved) {
                saved = run
                writes += 1
            }
            #expect(run.activeSeconds - saved.activeSeconds < 10.1 && run.session == saved.session)
        }
        #expect(saved.isFinished && Double(writes) < run.activeSeconds / 4)
    }
}
