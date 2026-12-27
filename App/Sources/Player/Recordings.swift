import AVFoundation
import AppLogic

/// The coach's lines as they were recorded. They are in the app itself, in `Voices/man` and `Voices/woman`, each named by
/// `Phrase.key`.
enum Recordings {
    static let rate = 24_000.0
    /// A choice is only offered with both voices there. Without them the coach speaks with a voice of the iPhone.
    static let areThere = CoachVoice.allCases.allSatisfy { url(Phrase.go, $0) != nil }

    static func url(_ line: String, _ who: CoachVoice) -> URL? {
        Bundle.main.url(forResource: Phrase.key(line), withExtension: "m4a", subdirectory: "Voices/\(who.rawValue)")
    }

    static func samples(_ line: String, _ who: CoachVoice) -> (samples: [Float], rate: Double)? {
        guard let url = url(line, who), let file = try? AVAudioFile(forReading: url),
            let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)), (try? file.read(into: buffer)) != nil,
            let data = buffer.floatChannelData
        else { return nil }
        return (Array(UnsafeBufferPointer(start: data[0], count: Int(buffer.frameLength))), file.processingFormat.sampleRate)
    }
}
