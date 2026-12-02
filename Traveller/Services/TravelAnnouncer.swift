import AVFoundation

/// The sound of a flight in CarPlay: a soft two-note chime, then a short spoken welcome
/// ("Welcome to Lisbon. It's 9:42 PM, 18 degrees and clear."). The radio is lowered
/// underneath and comes back up when it ends. Turned off in My Traveller on the phone.
@MainActor
final class TravelAnnouncer: NSObject {
    static let shared = TravelAnnouncer()

    private let engine = AVAudioEngine()
    private let chimeNode = AVAudioPlayerNode()
    private let synthesizer = AVSpeechSynthesizer()
    private var chimeBuffer: AVAudioPCMBuffer?
    private var pending: String?

    private override init() {
        super.init()
        synthesizer.delegate = self
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
        engine.attach(chimeNode)
        engine.connect(chimeNode, to: engine.mainMixerNode, format: format)
        chimeBuffer = Self.makeChime(format: format)
    }

    func announceArrival(in city: City) {
        guard LibraryStore.shared.announceArrivals else { return }
        synthesizer.stopSpeaking(at: .immediate)
        pending = welcome(to: city)
        AudioPlayer.shared.duck(true)

        if let chimeBuffer, (try? startEngine()) != nil {
            chimeNode.stop()
            chimeNode.scheduleBuffer(chimeBuffer, at: nil, options: []) { [weak self] in
                Task { @MainActor in self?.speakPending() }
            }
            chimeNode.play()
        } else {
            speakPending()
        }
    }

    private func startEngine() throws {
        if !engine.isRunning { try engine.start() }
    }

    private func speakPending() {
        guard let text = pending else { return }
        pending = nil
        let utterance = AVSpeechUtterance(string: text)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.95
        utterance.preUtteranceDelay = 0.1
        synthesizer.speak(utterance)
    }

    private func finished() {
        guard pending == nil, !synthesizer.isSpeaking else { return }
        AudioPlayer.shared.duck(false)
        engine.pause()
    }

    private func welcome(to city: City) -> String {
        var line = "Welcome to \(city.name)."
        if let w = AppModel.shared.weather[city.id] {
            line += " It's \(localTime(w.utcOffsetSeconds)), \(Int(w.temperature.rounded())) degrees and \(w.condition.label.lowercased())."
        }
        return line
    }

    /// Two soft bell tones, made here so the app ships no sound files.
    private static func makeChime(format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let rate = format.sampleRate
        let length = AVAudioFrameCount(rate * 1.6)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: length),
              let samples = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = length
        let notes: [(start: Double, freq: Double)] = [(0, 784), (0.42, 587.3)]   // G5, then D5
        for i in 0..<Int(length) {
            let t = Double(i) / rate
            var v = 0.0
            for note in notes where t >= note.start {
                let u = t - note.start
                let envelope = min(1, u / 0.008) * exp(-u * 3.2)
                v += envelope * (sin(2 * .pi * note.freq * u) + 0.25 * sin(4 * .pi * note.freq * u) + 0.08 * sin(6 * .pi * note.freq * u))
            }
            samples[i] = Float(v * 0.22)
        }
        return buffer
    }
}

extension TravelAnnouncer: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.finished() }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in self.finished() }
    }
}
