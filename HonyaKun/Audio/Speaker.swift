import AVFoundation

@MainActor
protocol SpeechOutput: AnyObject {
    /// Reads one passage. A newer passage replaces any that has not started yet.
    func enqueue(_ text: String, language: SpokenLanguage)
    /// Reads one passage and returns when it ends or is stopped.
    func play(_ text: String, language: SpokenLanguage) async
    func stop()
}

@MainActor
final class Speaker: NSObject, SpeechOutput, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    private var waiting: AVSpeechUtterance?
    private var current: ObjectIdentifier?
    private var completion: CheckedContinuation<Void, Never>?

    override init() {
        super.init()
        synthesizer.usesApplicationAudioSession = true
        synthesizer.delegate = self
    }

    func enqueue(_ text: String, language: SpokenLanguage) {
        let utterance = Self.utterance(text, language)
        if current == nil { start(utterance) } else { waiting = utterance }
    }

    func play(_ text: String, language: SpokenLanguage) async {
        stop()
        await withCheckedContinuation { continuation in
            completion = continuation
            start(Self.utterance(text, language))
        }
    }

    func stop() {
        waiting = nil
        current = nil
        synthesizer.stopSpeaking(at: .immediate)
        completion?.resume()
        completion = nil
    }

    private func start(_ utterance: AVSpeechUtterance) {
        current = ObjectIdentifier(utterance)
        synthesizer.speak(utterance)
    }

    private func finished(_ id: ObjectIdentifier) {
        // A callback for speech that was already stopped must not affect what plays now.
        guard current == id else { return }
        current = nil
        completion?.resume()
        completion = nil
        if let next = waiting {
            waiting = nil
            start(next)
        }
    }

    private static func utterance(_ text: String, _ language: SpokenLanguage) -> AVSpeechUtterance {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: language.rawValue)
        return utterance
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in finished(id) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in finished(id) }
    }
}
