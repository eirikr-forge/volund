import AVFoundation
import AppLogic

/// The coach's voice. Every line is spoken into memory a few steps ahead and then played like a recording, so a number comes
/// exactly when the rep is done.
///
/// The user's own music keeps playing. It steps back for a sentence and comes up again after it; a number goes over it.
/// Everything here happens on one queue of its own, because waking the speaker can take longer than a picture may.
final class Voice: @unchecked Sendable {
    static let shared = Voice()

    private struct Line {
        var buffer: AVAudioPCMBuffer
        var seconds: Double
    }

    private let queue = DispatchQueue(label: "dev.eirikr.volund.voice", qos: .userInitiated)
    private var engine = AVAudioEngine()
    private var speaker = AVAudioPlayerNode()
    /// One writes lines into memory, the other speaks at once when a line is not ready.
    private let writer = AVSpeechSynthesizer()
    private let live = AVSpeechSynthesizer()
    private let voice = Voice.best()
    private var format: AVAudioFormat?
    private var lines: [String: Line] = [:]
    private var asked: Set<String> = []
    private var isOn = false
    private var isLoud = true
    private var isDucking = false
    /// Goes up with every line, so an old plan to bring the music back does nothing.
    private var number = 0
    /// Goes up with every start, so an old plan to stop does nothing.
    private var starts = 0

    private init() {
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: nil) { @Sendable [weak self] _ in
            guard let self else { return }
            queue.async { self.rebuild() }
        }
    }

    /// The user can switch the voice off, also in the middle of a session.
    func set(isLoud: Bool) {
        queue.async { [self] in
            guard isLoud != self.isLoud else { return }
            if !isLoud { silence() }
            self.isLoud = isLoud
            if isLoud, isOn { wake() }
        }
    }

    func start() {
        queue.async { [self] in
            starts += 1
            isOn = true
            if isLoud { wake() }
        }
    }

    /// Gives the speaker back. Whatever was being said ends here.
    /// - Parameter seconds: time to finish the last words. A new start in the meantime takes the stop back.
    func stop(after seconds: Double = 0) {
        queue.async { [self] in
            let this = starts
            queue.asyncAfter(deadline: .now() + seconds) { [self] in
                guard isOn, starts == this else { return }
                isOn = false
                if isLoud { silence() }
                // The numbers are needed again next time; the rest belongs to this session.
                lines = lines.filter { Conductor.commonLines.contains($0.key) }
                asked = Set(lines.keys)
            }
        }
    }

    private func silence() {
        number += 1
        live.stopSpeaking(at: .immediate)
        if speaker.engine != nil { speaker.stop() }
        engine.stop()
        isDucking = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Stops talking in the middle of a line, for a skip or a pause.
    func hush() {
        queue.async { [self] in
            guard isOn, isLoud else { return }
            number += 1
            live.stopSpeaking(at: .immediate)
            if engine.isRunning { speaker.stop() }
            music(back: true)
        }
    }

    /// Gets lines ready, in the order they will be needed.
    func prepare(_ texts: [String]) {
        queue.async { [self] in
            guard isLoud else { return }
            for text in texts where asked.insert(text).inserted { write(text) }
        }
    }

    /// - Parameter quiet: seconds until the next line. The music only comes back when it is worth it.
    func say(_ text: String, isSentence: Bool, quiet: Double) {
        queue.async { [self] in
            guard isOn, isLoud else { return }
            number += 1
            let this = number
            if isSentence { music(back: false) }
            var seconds = Coach.seconds(toSay: text)
            if let line = lines[text], line.buffer.format == format, wakeEngine() {
                seconds = line.seconds
                speaker.scheduleBuffer(line.buffer, at: nil, options: .interrupts, completionHandler: nil)
                if !speaker.isPlaying { speaker.play() }
            } else {
                live.speak(utterance(text))
            }
            guard isDucking, quiet > seconds + 0.9 else { return }
            queue.asyncAfter(deadline: .now() + seconds + 0.15) { [self] in if number == this, isOn { music(back: true) } }
        }
    }

    // MARK: The speaker

    private func wake() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: isDucking ? [.duckOthers] : [.mixWithOthers])
        try? session.setActive(true)
        _ = wakeEngine()
    }

    private func wakeEngine() -> Bool {
        guard let format else { return false }
        if speaker.engine == nil {
            engine.attach(speaker)
            engine.connect(speaker, to: engine.mainMixerNode, format: format)
        }
        if !engine.isRunning {
            engine.prepare()
            try? engine.start()
        }
        return engine.isRunning
    }

    /// Headphones came or went: the engine stops by itself then, and starts best as a new one.
    private func rebuild() {
        guard !engine.isRunning else { return }
        (engine, speaker) = (AVAudioEngine(), AVAudioPlayerNode())
        if isOn, isLoud { _ = wakeEngine() }
    }

    /// Other sound is only turned down or up when the app takes the speaker anew, so it lets go of it for a moment, between two
    /// lines.
    private func music(back isBack: Bool) {
        guard isDucking == isBack else { return }
        isDucking = !isBack
        engine.pause()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        wake()
    }

    // MARK: Speaking into memory

    private func utterance(_ text: String) -> AVSpeechUtterance {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 1.04
        return utterance
    }

    private func write(_ text: String) {
        let pieces = Pieces()
        // Called from a thread of the system's own.
        writer.write(utterance(text)) { @Sendable [weak self] buffer in
            guard let self, let whole = pieces.add(buffer) else { return }
            queue.async { self.keep(text, whole.samples, whole.rate) }
        }
    }

    private func keep(_ text: String, _ samples: [Float], _ rate: Double) {
        // The voice leaves a gap before the first word. A count must not wait for it.
        let loud = samples.reduce(Float(0)) { max($0, abs($1)) }
        guard loud > 0.001, let first = samples.firstIndex(where: { abs($0) > loud * 0.02 }), let last = samples.lastIndex(where: { abs($0) > loud * 0.01 }),
            let made = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1), format == nil || format == made
        else { return }
        let start = max(0, first - Int(rate * 0.01))
        let count = min(samples.count, last + Int(rate * 0.05)) - start
        guard count > 0, let buffer = AVAudioPCMBuffer(pcmFormat: made, frameCapacity: AVAudioFrameCount(count)), let channel = buffer.floatChannelData?[0] else { return }
        // Every line comes out equally loud.
        let gain = min(4, 0.92 / loud)
        for index in 0..<count { channel[index] = samples[start + index] * gain }
        buffer.frameLength = AVAudioFrameCount(count)
        format = made
        lines[text] = Line(buffer: buffer, seconds: Double(count) / rate)
        if isOn, !engine.isRunning { wake() }
    }

    /// The pieces of one line, in the order they come.
    private final class Pieces: @unchecked Sendable {
        private let lock = NSLock()
        private var samples: [Float] = []
        private var rate = 0.0
        private var isDone = false

        /// The whole line once the last, empty piece is there.
        func add(_ buffer: AVAudioBuffer) -> (samples: [Float], rate: Double)? {
            guard let piece = buffer as? AVAudioPCMBuffer else { return nil }
            return lock.withLock {
                guard !isDone else { return nil }
                let count = Int(piece.frameLength)
                guard count > 0 else {
                    isDone = !samples.isEmpty
                    return isDone ? (samples, rate) : nil
                }
                rate = piece.format.sampleRate
                let step = piece.stride
                if let data = piece.floatChannelData {
                    for index in 0..<count { samples.append(data[0][index * step]) }
                } else if let data = piece.int16ChannelData {
                    for index in 0..<count { samples.append(Float(data[0][index * step]) / 32_768) }
                } else if let data = piece.int32ChannelData {
                    for index in 0..<count { samples.append(Float(data[0][index * step]) / 2_147_483_648) }
                }
                return nil
            }
        }
    }

    /// The best English voice on this iPhone. A better one the user downloads in the iPhone's own settings is used by itself.
    private static func best() -> AVSpeechSynthesisVoice? {
        func rank(_ voice: AVSpeechSynthesisVoice) -> Int {
            voice.quality.rawValue * 10 + (voice.language == "en-GB" ? 2 : voice.language == "en-US" ? 1 : 0)
        }
        return AVSpeechSynthesisVoice.speechVoices()
            .filter { voice in
                voice.language.hasPrefix("en") && !voice.voiceTraits.contains(.isNoveltyVoice) && !voice.voiceTraits.contains(.isPersonalVoice)
                    && !voice.identifier.contains("eloquence")
            }
            .max { (rank($0), $1.identifier) < (rank($1), $0.identifier) } ?? AVSpeechSynthesisVoice(language: "en-US")
    }
}
