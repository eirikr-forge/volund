import Core
import Foundation
import Testing

@testable import AppLogic

struct PhraseTests {
    private static let library = Setup.engine.library
    private static let lines = Phrase.all(library)
    private static let known = Set(lines)
    private static let folder = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../App/Voices").standardizedFileURL

    /// Whatever the sentences are made of, they are in the list.
    @Test func everySentenceIsInTheList() {
        for unit in Dose.Unit.allCases { for amount in 1...3_100 { #expect(Self.known.contains(Phrase.dose(amount, unit)), "\(amount) \(unit)") } }
        for total in 1...70 {
            for number in 1...total {
                if number > 1 { #expect(Self.known.contains(Phrase.set(number, of: total)), "set \(number) of \(total)") }
                #expect(Self.known.contains(Phrase.round(number, of: total)), "round \(number) of \(total)")
                if total > 1, let station = Phrase.station(number, of: total) { #expect(Self.known.contains(station)) }
            }
        }
        for rep in 0...3_100 {
            #expect(Self.known.contains(Phrase.goOn(from: rep)))
            if let count = Phrase.count(rep) { #expect(Self.known.contains(count)) }
        }
        for exercise in Self.library.exercises {
            #expect(([Phrase.first(exercise), Phrase.next(exercise)] + exercise.cues).allSatisfy(Self.known.contains), "\(exercise.id)")
        }
    }

    /// And whole sessions say nothing else: every kind of session, one's own workouts with odd amounts, and going on after a stop.
    @Test func noSessionSaysAnythingElse() {
        let coach = Coach(library: Self.library)
        var sessions = Runs.all.map(\.session)
        for (index, exercise) in Self.library.exercises.enumerated() {
            let amount = [3, 17, 34, 61, 127, 430][index % 6]
            sessions.append(.example([.example(exercise.id, engine: Setup.engine, dose: Dose(sets: 1 + index % 13, amount: amount, unit: exercise.defaultDose.unit))]))
        }
        for seed in 2...12 { sessions.append(Runs.session(Runs.healthy, .long, seed: UInt64(seed))) }
        var said: Set<String> = []
        for session in sessions {
            var run = Runs.run(session)
            for index in run.steps.indices { said.formUnion(coach.cues(for: index, in: run).compactMap(\.say)) }
            while !run.isFinished {
                run.advance(by: 7)
                said.formUnion(coach.cuesForCountIn(in: run).compactMap(\.say))
            }
        }
        #expect(said.subtracting(Self.known).isEmpty, "\(said.subtracting(Self.known).sorted())")
        #expect(said.count > 500, "\(said.count)")
    }

    @Test func aNumberIsSaidExactlyOrAsTheClosestOne() {
        #expect(Phrase.dose(1, .reps) == "1 rep." && Phrase.dose(12, .reps) == "12 reps." && Phrase.dose(57, .footContacts) == "About 55 landings.")
        #expect(Phrase.dose(40, .seconds) == "40 seconds." && Phrase.dose(120, .seconds) == "2 minutes." && Phrase.dose(1_120, .footContacts) == "About 1000 landings.")
        for (unit, most) in [(Dose.Unit.reps, 100), (.seconds, 600), (.footContacts, 3_000)] {
            for amount in 1...most {
                let line = Phrase.dose(amount, unit)
                guard line.hasPrefix("About "), let number = Int(line.split(separator: " ")[1]) else { continue }
                let said = number * (line.contains("minutes") ? 60 : 1)
                #expect(abs(said - amount) <= max(4, amount / 4), "\(amount) \(unit) is said as \(line)")
            }
        }
        #expect(Phrase.set(2, of: 4) == "Set 2 of 4." && Phrase.set(4, of: 4) == "Last set." && Phrase.set(12, of: 20) == "Set 12.")
        #expect(Phrase.round(1, of: 1) == "Round 1 of 1." && Phrase.round(8, of: 8) == "Last round.")
        #expect(Phrase.goOn(from: 4) == "On from rep 4." && Phrase.goOn(from: 1) == "Get set.")
        #expect(Phrase.count(100) == "100" && Phrase.count(110) == nil && Phrase.count(150) == "150")
    }

    /// Nothing in it is spelled out letter by letter, or read as a sign.
    @Test func everyLineCanBeReadAloud() {
        for line in Self.lines {
            let read = Phrase.read(line)
            #expect(read.last == "." || read.last == "!", "\(read)")
            #expect(read.allSatisfy { $0.isLetter || " ,.:'’-!".contains($0) }, "\(read)")
            #expect(!read.split { !$0.isLetter }.contains { $0.count > 1 && $0.allSatisfy(\.isUppercase) }, "\(read)")
        }
        #expect(Phrase.read("7") == "Seven." && Phrase.read("Set 2 of 4.") == "Set two of four." && Phrase.read("About 1500 landings.") == "About one thousand five hundred landings.")
        #expect(Phrase.words(21) == "twenty-one" && Phrase.words(350) == "three hundred fifty" && Phrase.words(3_000) == "three thousand")
        #expect(Phrase.spokenNames.keys.allSatisfy { Self.library[$0] != nil })
    }

    /// The recordings are made from this file. After a change: `swift run --package-path Core fit-debug lines > App/Voices/lines.txt`
    @Test func theFileWithAllLinesIsUpToDate() throws {
        #expect(try String(contentsOf: Self.folder.appending(path: "lines.txt"), encoding: .utf8) == Phrase.file(Self.library))
    }

    /// One recording for each line and voice, and none too many. Until they are there, the iPhone speaks.
    @Test func everyLineIsRecordedByBoth() throws {
        let keys = Self.lines.map(Phrase.key)
        #expect(Set(keys).count == keys.count && keys.allSatisfy { (1...60).contains($0.count) }, "\(Dictionary(grouping: keys) { $0 }.filter { $1.count > 1 }.keys)")
        let folders = CoachVoice.allCases.map { Self.folder.appending(path: $0.rawValue) }.filter { FileManager.default.fileExists(atPath: $0.path()) }
        #expect(folders.isEmpty || folders.count == CoachVoice.allCases.count)
        for folder in folders {
            let files = Set(try FileManager.default.contentsOfDirectory(atPath: folder.path()))
            let wanted = Set(keys.map { "\($0).m4a" })
            #expect(wanted.subtracting(files).isEmpty, "not recorded in \(folder.lastPathComponent): \(wanted.subtracting(files).sorted().prefix(20))")
            #expect(files.subtracting(wanted).isEmpty, "not needed in \(folder.lastPathComponent): \(files.subtracting(wanted).sorted().prefix(20))")
        }
    }

    /// A line of the iPhone's own voice is brought to the rate of the recordings, so both go through one speaker.
    @Test func aLineKeepsItsPitchAtAnotherRate() {
        let tone = (0..<22_050).map { Float(sin(Double($0) * 2 * .pi * 440 / 22_050)) }
        let other = SpokenLine.resampled(tone, from: 22_050, to: 24_000)
        #expect(other.count == 24_000)
        let furthest = other.indices.dropLast(40).map { abs(Double(other[$0]) - sin(Double($0) * 2 * .pi * 440 / 24_000)) }.max()!
        #expect(furthest < 0.01, "\(furthest)")
        #expect(SpokenLine.resampled(tone, from: 24_000, to: 24_000) == tone && SpokenLine.resampled([], from: 1, to: 2).isEmpty)
    }
}
