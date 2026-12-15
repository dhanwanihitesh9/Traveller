import AVFoundation

/// The sound of a flight in CarPlay: a soft two-note chime, a hello in the city's own
/// language, then a short welcome ("Welcome to Lisbon. It's 9:42 PM, 18 degrees and clear.").
/// The radio fades out for it and fades back in afterwards. Turned off in My Traveller.
@MainActor
final class TravelAnnouncer: NSObject {
    static let shared = TravelAnnouncer()

    private let engine = AVAudioEngine()
    private let chimeNode = AVAudioPlayerNode()
    private let synthesizer = AVSpeechSynthesizer()
    private var chimeBuffer: AVAudioPCMBuffer?
    private var pending: [AVSpeechUtterance] = []
    private var speaking = 0
    private var flight = 0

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
        flight += 1
        let thisFlight = flight
        synthesizer.stopSpeaking(at: .immediate)
        speaking = 0
        pending = utterances(for: city)
        AudioPlayer.shared.duck(true)

        // Never leave the radio silent if speech fails to start or finish.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(15))
            guard let self, self.flight == thisFlight, self.speaking > 0 || !self.pending.isEmpty else { return }
            self.synthesizer.stopSpeaking(at: .immediate)
            self.pending = []
            self.speaking = 0
            self.done()
        }

        if let chimeBuffer, (try? startEngine()) != nil {
            chimeNode.stop()
            chimeNode.scheduleBuffer(chimeBuffer, at: nil, options: []) { [weak self] in
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(250))
                    guard let self, self.flight == thisFlight else { return }
                    self.speakPending()
                }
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
        guard !pending.isEmpty else { return done() }
        let list = pending
        pending = []
        speaking = list.count
        list.forEach(synthesizer.speak)
    }

    private func utteranceFinished() {
        speaking = max(0, speaking - 1)
        if speaking == 0, pending.isEmpty { done() }
    }

    private func done() {
        AudioPlayer.shared.duck(false)
        engine.pause()
    }

    // MARK: Words

    private func utterances(for city: City) -> [AVSpeechUtterance] {
        var out: [AVSpeechUtterance] = []

        if let hello = Greeting.for(city.countryCode) {
            // Native script and voice when the device has that language; otherwise the
            // romanised word in the default voice.
            let voice = AVSpeechSynthesisVoice(language: hello.language)
            let u = AVSpeechUtterance(string: voice != nil ? hello.native : hello.romanised)
            u.voice = voice
            u.rate = AVSpeechUtteranceDefaultSpeechRate * 0.92
            u.postUtteranceDelay = 0.25
            out.append(u)
        }

        var line = "Welcome to \(city.name)."
        if let w = AppModel.shared.weather[city.id] {
            line += " It's \(localTime(w.utcOffsetSeconds)), \(Int(w.temperature.rounded())) degrees and \(w.condition.label.lowercased())."
        }
        let welcome = AVSpeechUtterance(string: line)
        welcome.rate = AVSpeechUtteranceDefaultSpeechRate * 0.95
        out.append(welcome)
        return out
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
        Task { @MainActor in self.utteranceFinished() }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in self.utteranceFinished() }
    }
}

/// "Hello" in the main language of each country on the globe.
struct Greeting {
    let native: String
    let romanised: String
    let language: String

    static func `for`(_ countryCode: String) -> Greeting? { table[countryCode] }

    private static let table: [String: Greeting] = {
        let rows: [(String, String, String, String)] = [
            ("AE", "مرحبا", "Marhaba", "ar-SA"),
            ("AM", "Բարև ձեզ", "Barev dzez", "hy-AM"),
            ("AR", "¡Hola!", "Hola", "es-MX"),
            ("AT", "Servus!", "Servus", "de-DE"),
            ("AU", "G'day!", "G'day", "en-AU"),
            ("AZ", "Salam!", "Salam", "az-AZ"),
            ("BD", "নমস্কার", "Nomoshkar", "bn-IN"),
            ("BE", "Bonjour !", "Bonjour", "fr-FR"),
            ("BR", "Olá!", "Olá", "pt-BR"),
            ("CA", "Hello, bonjour!", "Hello, bonjour", "en-CA"),
            ("CH", "Grüezi!", "Grüezi", "de-DE"),
            ("CL", "¡Hola!", "Hola", "es-MX"),
            ("CO", "¡Hola!", "Hola", "es-MX"),
            ("CU", "¡Hola!", "Hola", "es-MX"),
            ("CZ", "Dobrý den!", "Dobry den", "cs-CZ"),
            ("DE", "Hallo!", "Hallo", "de-DE"),
            ("DK", "Hej!", "Hej", "da-DK"),
            ("EG", "أهلاً", "Ahlan", "ar-SA"),
            ("ES", "¡Hola!", "Hola", "es-ES"),
            ("ET", "ሰላም", "Selam", "am-ET"),
            ("FI", "Hei!", "Hei", "fi-FI"),
            ("FR", "Bonjour !", "Bonjour", "fr-FR"),
            ("GB", "Hello!", "Hello", "en-GB"),
            ("GE", "გამარჯობა", "Gamarjoba", "ka-GE"),
            ("GH", "Akwaaba!", "Akwaaba", "en-GB"),
            ("GR", "Γειά σας!", "Yia sas", "el-GR"),
            ("HK", "你好", "Nei hou", "zh-HK"),
            ("HU", "Szia!", "Szia", "hu-HU"),
            ("ID", "Selamat datang!", "Selamat datang", "id-ID"),
            ("IE", "Dia dhuit!", "Dia dhuit", "en-IE"),
            ("IN", "नमस्ते", "Namaste", "hi-IN"),
            ("IS", "Halló!", "Hallo", "is-IS"),
            ("IT", "Ciao!", "Ciao", "it-IT"),
            ("JM", "Wah gwaan!", "Wah gwaan", "en-GB"),
            ("JO", "مرحبا", "Marhaba", "ar-SA"),
            ("JP", "こんにちは", "Konnichiwa", "ja-JP"),
            ("KE", "Jambo!", "Jambo", "en-GB"),
            ("KR", "안녕하세요", "Annyeonghaseyo", "ko-KR"),
            ("LB", "مرحبا", "Marhaba", "ar-SA"),
            ("LK", "ආයුබෝවන්", "Ayubowan", "si-LK"),
            ("MA", "السلام", "Salam", "ar-SA"),
            ("ME", "Zdravo!", "Zdravo", "hr-HR"),
            ("MX", "¡Hola!", "Hola", "es-MX"),
            ("MY", "Selamat datang!", "Selamat datang", "ms-MY"),
            ("NG", "Hello, welcome!", "Hello, welcome", "en-GB"),
            ("NL", "Hallo!", "Hallo", "nl-NL"),
            ("NO", "Hei!", "Hei", "nb-NO"),
            ("NP", "नमस्ते", "Namaste", "hi-IN"),
            ("NZ", "Kia ora!", "Kia ora", "en-NZ"),
            ("OM", "مرحبا", "Marhaba", "ar-SA"),
            ("PE", "¡Hola!", "Hola", "es-MX"),
            ("PH", "Mabuhay!", "Mabuhay", "en-GB"),
            ("PK", "السلام علیکم", "Assalam o alaikum", "ar-SA"),
            ("PL", "Dzień dobry!", "Dzien dobry", "pl-PL"),
            ("PT", "Olá!", "Olá", "pt-PT"),
            ("QA", "مرحبا", "Marhaba", "ar-SA"),
            ("RO", "Bună ziua!", "Buna ziua", "ro-RO"),
            ("RS", "Zdravo!", "Zdravo", "hr-HR"),
            ("SE", "Hej!", "Hej", "sv-SE"),
            ("SG", "Hello lah!", "Hello lah", "en-GB"),
            ("TH", "สวัสดี", "Sawasdee", "th-TH"),
            ("TR", "Merhaba!", "Merhaba", "tr-TR"),
            ("TW", "你好", "Ni hao", "zh-TW"),
            ("UA", "Вітаю!", "Vitayu", "uk-UA"),
            ("US", "Hey there!", "Hey there", "en-US"),
            ("VN", "Xin chào!", "Xin chao", "vi-VN"),
            ("ZA", "Sawubona!", "Sawubona", "en-ZA"),
            ("BH", "مرحبا", "Marhaba", "ar-SA"),
            ("CN", "你好", "Ni hao", "zh-CN"),
            ("IR", "سلام", "Salaam", "ar-SA"),
            ("KW", "مرحبا", "Marhaba", "ar-SA"),
            ("KZ", "Сәлеметсіз бе!", "Salemetsiz be", "ru-RU"),
            ("SA", "مرحبا", "Marhaba", "ar-SA"),
            ("TN", "عسلامة", "Aslema", "ar-SA"),
            ("TZ", "Karibu!", "Karibu", "en-GB"),
            ("UZ", "Assalomu alaykum!", "Assalomu alaykum", "en-GB"),
        ]
        return Dictionary(uniqueKeysWithValues: rows.map { ($0.0, Greeting(native: $0.1, romanised: $0.2, language: $0.3)) })
    }()
}
