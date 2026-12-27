#if canImport(AVFAudio)
    import AVFAudio
    import Foundation
    import Testing

    @testable import AppLogic

    /// The coach's recordings, opened as an iPhone opens them. Only a Mac can do that, so these run in the cloud.
    struct RecordingTests {
        /// Every file can be read, without the short lead-in its format has, is as loud as all others, and as long as its words need.
        @Test(arguments: CoachVoice.allCases) func everyRecordingCanBePlayed(_ who: CoachVoice) throws {
            let folder = PhraseTests.folder.appending(path: who.rawValue)
            #expect(FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)))
            var faults: [String] = []
            for line in Phrase.all(Setup.engine.library) {
                let key = Phrase.key(line), url = folder.appending(path: "\(key).m4a")
                guard let file = try? AVAudioFile(forReading: url),
                    let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)), (try? file.read(into: buffer)) != nil,
                    let data = buffer.floatChannelData
                else {
                    faults.append("\(key): cannot be read")
                    continue
                }
                let samples = Array(UnsafeBufferPointer(start: data[0], count: Int(buffer.frameLength)))
                let rate = file.processingFormat.sampleRate, seconds = Double(samples.count) / rate, letters = Double(Phrase.read(line).count)
                let peak = samples.reduce(Float(0)) { max($0, abs($1)) }
                let heard = samples.filter { abs($0) > peak * 0.05 }
                let power = 10 * log10(Double(heard.reduce(Float(0)) { $0 + $1 * $1 }) / Double(max(1, heard.count)))
                if rate != 24_000 || file.processingFormat.channelCount != 1 { faults.append("\(key): \(rate) Hz, \(file.processingFormat.channelCount) channels") }
                if let told = Self.length(try Data(contentsOf: url)), abs(told - seconds) > 0.02 { faults.append("\(key): \(seconds) s instead of \(told) s") }
                if seconds < 0.15 + letters * 0.03 || seconds > 1.6 + letters * 0.13 { faults.append("\(key): \(seconds) s for “\(line)”") }
                if peak > 1 || !(-20 ... -12).contains(power) { faults.append("\(key): \(power) dB, highest point \(peak)") }
            }
            #expect(faults.isEmpty, "\(who.title), \(faults.count) faults: \(faults.prefix(12).joined(separator: "; "))")
        }

        /// How long the sound is without its lead-in, as the file itself says.
        private static func length(_ data: Data) -> Double? {
            func number(after name: String, _ offset: Int) -> Double? {
                guard let place = data.range(of: Data(name.utf8), options: .backwards)?.upperBound, place + offset + 4 <= data.endIndex else { return nil }
                return Double(data[(place + offset)..<(place + offset + 4)].reduce(UInt32(0)) { $0 << 8 | UInt32($1) })
            }
            // Version and flags come first in both; then the dates in one, and the count of entries in the other.
            guard let scale = number(after: "mvhd", 12), let length = number(after: "elst", 8), scale > 0 else { return nil }
            return length / scale
        }
    }
#endif
