import Foundation

enum SpeechEvent: Sendable {
    /// Recognition for this language has started. Audio captured before this is not lost.
    case ready(SpokenLanguage)
    case partial(String, SpokenLanguage)
    case final(String, SpokenLanguage, startMs: Int, endMs: Int)
    case audioPart(AudioPart)
    case problem(TimelineEvent.Kind)
}

typealias SpeechHandler = @MainActor @Sendable (SpeechEvent) -> Void

/// Turns sound into passages. The microphone and the scripted demo both implement it.
protocol SpeechSource: Sendable {
    func start(language: SpokenLanguage, audioFolder: URL?, clock: SessionClock,
               handler: @escaping SpeechHandler) async throws
    /// Switches the recognizer at once; `nil` stops recognition while recording continues.
    /// The returned task ends after the previous recognizer has delivered its last passage.
    @discardableResult
    func listen(to language: SpokenLanguage?) -> Task<Void, Never>
    /// Finalizes the speech so far without changing the recognizer.
    func cut()
    func pause() async
    func resume(language: SpokenLanguage?) async throws
    func stop() async
}
