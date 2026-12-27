import ContentPolicy
@testable import Core
import Figure
import Foundation
import Testing

@testable import AppLogic

@Suite struct CoachTests {
    let engine = Setup.engine
    let coach = Coach(library: Setup.engine.library)

    /// Every step of every kind of session.
    private func eachStep(_ body: (String, SessionRun, SessionStep, [Cue]) -> Void) {
        for (name, session) in Runs.all {
            let run = Runs.run(session)
            for index in run.steps.indices { body("\(name) step \(index) \(run.steps[index].kind) \(run.item(at: run.steps[index].place).exerciseID)", run, run.steps[index], coach.cues(for: index, in: run)) }
        }
    }

    @Test func theVoiceNeverTalksOverItselfAndIsNeverLate() {
        eachStep { name, _, step, cues in
            #expect(cues.map(\.at) == cues.map(\.at).sorted(), "\(name)")
            #expect(cues.allSatisfy { (0...step.seconds + 1e-6).contains($0.at) }, "\(name)")
            let spoken = cues.filter { $0.say != nil }
            for (a, b) in zip(spoken, spoken.dropFirst()) {
                // "Go", a number and the three counts are short words.
                let length = a.say!.count <= 3 ? 0.6 : Coach.seconds(toSay: a.say!)
                #expect(a.at + length <= b.at + 1e-6, "\(name): “\(a.say!)” at \(a.at) runs into “\(b.say!)” at \(b.at)")
            }
        }
    }

    @Test func everyWayIntoWorkNamesItAndCountsItIn() {
        eachStep { name, run, step, cues in
            let said = cues.compactMap(\.say)
            switch step.kind {
            case .work: #expect(said.first == "Go." && cues.first?.feel != nil && cues.last?.feel != nil, "\(name)")
            case .sideSwitch: #expect(said == ["Switch. Right side.", "3", "2", "1"], "\(name)")
            case .getReady, .transition, .rest, .roundRest:
                #expect(Array(said.suffix(3)) == ["3", "2", "1"], "\(name)")
                let exercise = engine.library[run.item(at: step.place).exerciseID]!
                if step.set == 0 || run.session.blocks[step.place.block].interval != nil {
                    #expect(said.contains { $0.contains(Phrase.name(exercise)) }, "\(name): \(said)")
                } else {
                    #expect(said.contains { $0.hasPrefix("Set ") || $0 == "Last set." }, "\(name): \(said)")
                }
            }
        }
    }

    @Test func everyRepIsFeltAndEachSetHasOneCue() {
        var sets = 0
        var withCue = 0
        eachStep { name, run, step, cues in
            guard step.kind.isWork else { return }
            let item = run.item(at: step.place)
            let feel = cues.compactMap(\.feel)
            let isRound = run.session.blocks[step.place.block].interval != nil
            #expect(feel.first == (isRound ? .roundWork : .workStarts) && feel.last == (isRound ? .roundRest : item.sides == 2 && step.side == .left ? .sideDone : .setDone), "\(name)")
            if item.dose.unit != .seconds { #expect((item.dose.amount - 1...item.dose.amount).contains(feel.filter { $0 == .rep }.count), "\(name)") }
            sets += 1
            let own = Set(engine.library[item.exerciseID]!.cues)
            let count = cues.filter { $0.say.map(own.contains) ?? false }.count
            #expect(count <= 1, "\(name)")
            withCue += count
        }
        #expect(Double(withCue) / Double(sets) > 0.9, "\(withCue) of \(sets) sets have a cue")
    }

    @Test func aSetOfSquatsSoundsLikeThis() {
        let run = Runs.run(.example([.example("squat", engine: engine, dose: Dose(sets: 2, amount: 6, unit: .reps))]))
        func said(_ index: Int) -> [String] { coach.cues(for: index, in: run).compactMap(\.say) }
        #expect(said(0) == ["First: Squat.", "6 reps.", "Feet shoulder width, heels down.", "3", "2", "1"])
        #expect(said(1) == ["Go.", "1", "Sit between your hips.", "2", "3", "4", "5", "Last one.", "6"])
        #expect(said(2) == ["Rest.", "Last set.", "3", "2", "1"])
        #expect(said(3)[1...].contains("Knees over your second toes."))
        // The count comes when the rep is done, at the top.
        #expect(coach.cues(for: 1, in: run).first { $0.say == "1" }?.at == 5)
    }

    @Test func aHoldAndARoundSoundLikeThis() {
        let hold = Runs.run(.example([.example("side-plank", engine: engine, dose: Dose(sets: 1, amount: 40, unit: .seconds))]))
        #expect(coach.cues(for: 1, in: hold).compactMap(\.say) == ["Go.", "Straight line from ankles to head.", "Halfway.", "10 seconds.", "3", "2", "1"])
        let rounds = Runs.run(Runs.intervals(Runs.record(), .steady))
        let index = rounds.steps.firstIndex { $0.kind == .roundRest }!
        let said = coach.cues(for: index, in: rounds).compactMap(\.say)
        #expect(said.first == "Rest." && said[1].hasPrefix("Round 2 of ") && said[2].hasPrefix("Station 1 of ") && said[3] == Phrase.next(engine.library[rounds.item(at: rounds.steps[index].place).exerciseID]!))
    }

    @Test func goingOnAfterAStopSaysFromWhere() {
        var run = Runs.run(.example([.example("squat", engine: engine, dose: Dose(sets: 1, amount: 8, unit: .reps))]))
        Runs.go(&run) { $0.doneNow == 3 }
        run.hold(.call, at: Setup.now)
        run.release(.call, at: Setup.now)
        #expect(coach.cuesForCountIn(in: run).compactMap(\.say) == ["On from rep 4.", "3", "2", "1"])
    }

    @Test func noBannedWords() throws {
        let words = try ContentPolicy.bannedTerms()
        var texts = Set([Phrase.farewell])
        eachStep { _, _, _, cues in texts.formUnion(cues.compactMap(\.say)) }
        for text in texts { for word in words { #expect(!text.localizedCaseInsensitiveContains(word), "\(text)") } }
    }
}

@Suite struct SoundTests {
    @Test func everySoundIsShortCleanAndLoudEnough() {
        for sound in Sound.allCases {
            let samples = sound.samples
            #expect(abs(Double(samples.count) / Sound.rate - sound.seconds) < 0.001 && sound.seconds <= 0.5)
            #expect(samples.allSatisfy { $0.isFinite && abs($0) <= 0.71 } && samples.map(abs).max()! > 0.2)
            // It begins and ends in silence.
            #expect(abs(samples.first!) < 0.001 && abs(samples.last!) < 0.001)
        }
        #expect(Set(Sound.allCases.map(\.samples)).count == Sound.allCases.count)
    }

    /// A sound never falls on a word: neither the words before it, nor its own, nor the next ones.
    @Test func noSoundFallsOnAWord() {
        let coach = Coach(library: Setup.engine.library)
        for (name, session) in Runs.all {
            let run = Runs.run(session)
            var (busy, anvils) = (0.0, 0)
            var start = 0.0
            for index in run.steps.indices {
                for cue in coach.cues(for: index, in: run) {
                    let at = start + cue.at
                    if let sound = cue.sound(isVoiceOn: true) {
                        #expect(at >= busy - 0.001, "\(name), step \(index): \(sound) at \(at), a word until \(busy)")
                        busy = at + sound.seconds
                        if sound == .anvil { anvils += 1 }
                    } else if cue.say != nil {
                        #expect(at >= busy - 0.6, "\(name), step \(index)")
                    }
                    if let say = cue.say { busy = max(busy, at + (cue.sound?.seconds ?? 0)) + Coach.seconds(toSay: say) }
                    #expect(cue.feel != .count || (cue.sound(isVoiceOn: true) == nil && cue.sound(isVoiceOn: false) == .tick))
                }
                start += run.steps[index].seconds
            }
            #expect(anvils > 0 || session.blocks.allSatisfy { $0.interval != nil })
        }
    }
}
