import Core
import Foundation
import Testing

@testable import AppLogic

struct SpeechTests {
    /// Whole sessions, with voices that are quicker and much slower than the estimate.
    @Test(arguments: [0.8, 1.0, 1.3, 1.6]) func noSentenceIsEverCutOff(pace: Double) {
        var (sentences, kept, late) = (0, 0, 0.0)
        var (counts, counted) = (0, 0)
        for (name, session) in Runs.all {
            var run = Runs.run(session)
            var conductor = Conductor(library: Setup.engine.library)
            var speech = Speech()
            var now = 100.0
            var heard: [(text: String, from: Double, to: Double)] = []
            while !run.isFinished {
                let passages = run.advance(by: 0.05)
                now += 0.05
                for played in conductor.play(passages, of: run) {
                    guard let text = played.cue.say else { continue }
                    let seconds = Coach.seconds(toSay: text) * pace
                    // The music goes down first when nobody has talked for a while.
                    let isFirst = played.cue.isSentence && now - (heard.last?.to ?? 0) > 1
                    let wait = max(played.cue.sound?.seconds ?? 0, isFirst ? speech.busy(at: now) : 0) + (isFirst ? 0.25 : 0)
                    let start = speech.start(of: text, seconds: seconds, at: now, after: wait)
                    if played.cue.feel == .count { (counts, counted) = (counts + 1, counted + (start == nil ? 0 : 1)) }
                    if Int(text) == nil, text != Phrase.go {
                        sentences += 1
                        if let start { (kept, late) = (kept + 1, max(late, start)) }
                    }
                    if text == Phrase.go { #expect(start == played.cue.sound?.seconds ?? 0, "\(name): Go is late") }
                    if let start { heard.append((text, now + start, now + start + seconds)) }
                }
            }
            for (one, next) in zip(heard, heard.dropFirst()) where next.text != Phrase.go && Int(one.text) == nil && one.text != Phrase.go {
                #expect(next.from >= one.to - 1e-6, "\(name): \(next.text) cuts off \(one.text)")
            }
        }
        #expect(Double(counted) / Double(counts) > (pace <= 1 ? 0.99 : pace < 1.5 ? 0.9 : 0.75), "\(counted) of \(counts) of three, two, one at \(pace)")
        #expect(sentences > 1_000 && late <= Speech.longestWait + 1)
        // At the pace the coach plans with, all of them are heard, and nearly all with a voice a third slower.
        #expect(Double(kept) / Double(sentences) > (pace <= 1 ? 0.999 : pace < 1.5 ? 0.98 : 0.9), "\(kept) of \(sentences) at \(pace)")
    }

    @Test func aNumberGivesWayAndGoNeverDoes() {
        var speech = Speech()
        #expect(speech.start(of: "Keep the heel down.", seconds: 2, at: 10, after: 0.2) == 0.2)
        #expect(speech.start(of: "4", seconds: 0.4, at: 11) == nil)
        #expect(speech.start(of: "5", seconds: 0.4, at: 12) == 12.2 - 12)
        #expect(speech.start(of: "Last one.", seconds: 1, at: 12.3) != 0)
        #expect(speech.start(of: Phrase.go, seconds: 0.4, at: 12.5) == 0)
        _ = speech.start(of: "Keep the heel down.", seconds: 2, at: 20)
        speech.stop()
        #expect(speech.start(of: "4", seconds: 0.4, at: 20.1) == 0)
    }

    @Test func everyLineIsEquallyLoudAndEndsSoftly() throws {
        let rate = 22_050.0
        /// A hum with silence round it, and one high crack in it.
        func hum(_ height: Float, _ seconds: Double, crack: Float = 1) -> [Float] {
            let quiet = [Float](repeating: 0, count: Int(rate * 0.3))
            var sound = (0..<Int(rate * seconds)).map { height * Float(sin(Double($0) * 2 * .pi * 180 / rate)) }
            sound[sound.count / 2] = height * crack
            return quiet + sound + quiet
        }
        func power(_ line: [Float]) -> Float { let middle = line[(line.count / 4)..<(line.count * 3 / 4)]; return (middle.reduce(0) { $0 + $1 * $1 } / Float(middle.count)).squareRoot() }
        let quiet = try #require(SpokenLine.ready(hum(0.05, 0.4), rate: rate)), loud = try #require(SpokenLine.ready(hum(0.6, 3), rate: rate))
        let sharp = try #require(SpokenLine.ready(hum(0.2, 1, crack: 4.5), rate: rate))
        for line in [quiet, loud, sharp] {
            #expect(abs(power(line) - SpokenLine.loudness) < 0.02 && line.allSatisfy { abs($0) <= 0.95 && $0.isFinite })
            #expect(abs(line[0]) < 0.001 && abs(line[line.count - 1]) < 0.001)
        }
        #expect(abs(Double(quiet.count) / rate - 0.4) < 0.12 && abs(Double(loud.count) / rate - 3) < 0.12)
        #expect(SpokenLine.ready([], rate: rate) == nil && SpokenLine.ready([Float](repeating: 0, count: 400), rate: rate) == nil)
        #expect(SpokenLine.ready([0.5], rate: rate) != nil)
    }
}
