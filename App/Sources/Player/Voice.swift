import AVFoundation
import AppLogic

/// The coach's voice. Every line is spoken into memory a few steps ahead and then played like a recording, so a number comes
/// exactly when the rep is done.
///
/// The sounds of the session go through the same engine, so a word can wait for the end of a sound.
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
    private var bell = AVAudioPlayerNode()
    private let bellFormat = AVAudioFormat(standardFormatWithSampleRate: Sound.rate, channels: 1)
    private var sounds: [Sound: AVAudioPCMBuffer] = [:]
    /// One writes lines into memory, the other speaks at once when a line is not ready.
    private let writer = AVSpeechSynthesizer()
    private let live = AVSpeechSynthesizer()
    private let voice = Voice.best()
    private var format: AVAudioFormat?
    private var lines: [String: Line] = [:]
    private var asked: Set<String> = []
    private var isOn = false
    private var speaks = true
    private var rings = true
    private var isLoud: Bool { speaks || rings }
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

    /// The user can switch the voice and the sounds off, also in the middle of a session.
    func set(speaks: Bool, rings: Bool) {
        queue.async { [self] in
            guard speaks != self.speaks || rings != self.rings else { return }
            if self.speaks, !speaks { stopTalking() }
            if isLoud, !speaks, !rings { silence() }
            (self.speaks, self.rings) = (speaks, rings)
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
        if bell.engine != nil { bell.stop() }
        engine.stop()
        isDucking = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Stops talking in the middle of a line, for a skip or a pause.
    func hush() { queue.async { [self] in stopTalking() } }

    private func stopTalking() {
        guard isOn, speaks else { return }
        number += 1
        live.stopSpeaking(at: .immediate)
        if engine.isRunning, speaker.engine != nil { speaker.stop() }
        music(back: true)
    }

    /// Gets lines ready, in the order they will be needed.
    func prepare(_ texts: [String]) {
        queue.async { [self] in
            guard speaks else { return }
            for text in texts where asked.insert(text).inserted { write(text) }
        }
    }

    /// The sound first, and the words once it is over.
    /// - Parameter quiet: seconds until something is heard again. The music only comes back when it is worth it.
    func play(_ sound: Sound?, _ text: String?, isSentence: Bool, quiet: Double) {
        queue.async { [self] in
            guard isOn, isLoud else { return }
            // A new line takes the place of the one before it, also of one that is still waiting for its sound.
            if text != nil { number += 1 }
            let (this, start) = (number, starts)
            let wait = sound.map { rings && ring($0) ? $0.seconds : 0 } ?? 0
            guard let text, speaks else { return }
            guard wait > 0 else { return say(text, isSentence: isSentence, quiet: quiet) }
            queue.asyncAfter(deadline: .now() + wait) { [self] in
                if number == this, starts == start, isOn, speaks { say(text, isSentence: isSentence, quiet: quiet - wait) }
            }
        }
    }

    private func ring(_ sound: Sound) -> Bool {
        guard let buffer = sounds[sound] ?? made(sound), wakeEngine() else { return false }
        bell.scheduleBuffer(buffer, at: nil, options: .interrupts, completionHandler: nil)
        if !bell.isPlaying { bell.play() }
        return true
    }

    private func made(_ sound: Sound) -> AVAudioPCMBuffer? {
        let samples = sound.samples
        guard let bellFormat, let buffer = AVAudioPCMBuffer(pcmFormat: bellFormat, frameCapacity: AVAudioFrameCount(samples.count)), let channel = buffer.floatChannelData?[0]
        else { return nil }
        for index in samples.indices { channel[index] = samples[index] }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        sounds[sound] = buffer
        return buffer
    }

    private func say(_ text: String, isSentence: Bool, quiet: Double) {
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

    // MARK: The speaker

    private func wake() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: isDucking ? [.duckOthers] : [.mixWithOthers])
        try? session.setActive(true)
        _ = wakeEngine()
    }

    private func wakeEngine() -> Bool {
        // The voice says how its lines are written only with the first of them, so it joins later than the sounds.
        let isVoiceNew = format != nil && speaker.engine == nil
        if engine.isRunning, isVoiceNew { engine.pause() }
        if bell.engine == nil, let bellFormat {
            engine.attach(bell)
            engine.connect(bell, to: engine.mainMixerNode, format: bellFormat)
        }
        if isVoiceNew {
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
        (engine, speaker, bell) = (AVAudioEngine(), AVAudioPlayerNode(), AVAudioPlayerNode())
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
        if isOn, !engine.isRunning || speaker.engine == nil { wake() }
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
