import Foundation

/// Plays a scripted, fictional talk so that every screen works without a microphone.
final class DemoSource: SpeechSource, @unchecked Sendable {
    static let english = [
        "We tested 120 devices.",
        "Only 12 failed, not 20.",
        "Most of those were from the first production run.",
        "The new seal keeps water out for at least 30 minutes.",
        "We have not confirmed the results below zero degrees.",
        "The next test starts in March.",
    ]
    static let japanese = ["その12台に試作機は含まれますか？", "次の試験の条件を教えてください。"]
    static let memos = ["これは私の推測。量産機で再確認する。", "この手法は面白い。あとで調べる。"]

    private let lock = NSLock()
    private let wordDelay: Duration
    private var task: Task<Void, Never>?
    private var clock = SessionClock()
    private var handler: SpeechHandler?
    private var positions: [SpokenLanguage: Int] = [:]

    init(wordDelay: Duration = .milliseconds(260)) { self.wordDelay = wordDelay }

    func start(language: SpokenLanguage, audioFolder: URL?, clock: SessionClock,
               handler: @escaping SpeechHandler) async throws {
        lock.withLock {
            self.clock = clock
            self.handler = handler
        }
        listen(to: language)
    }

    @discardableResult
    func listen(to language: SpokenLanguage?) -> Task<Void, Never> {
        lock.withLock {
            task?.cancel()
            task = nil
            if let language, let handler {
                let clock = clock
                task = Task { await self.run(language, clock: clock, handler: handler) }
            }
        }
        return Task {}
    }

    func cut() {}
    func pause() async { listen(to: nil) }
    func resume(language: SpokenLanguage?) async throws { listen(to: language) }
    func stop() async { listen(to: nil) }

    private func nextLine(_ language: SpokenLanguage) -> String {
        lock.withLock {
            let position = positions[language, default: 0]
            positions[language] = position + 1
            switch language {
            case .english: return Self.english[position % Self.english.count]
            // The demo cannot know which button was pressed, so it alternates questions and memos.
            case .japanese:
                let lines = position.isMultiple(of: 2) ? Self.japanese : Self.memos
                return lines[position / 2 % lines.count]
            }
        }
    }

    private func run(_ language: SpokenLanguage, clock: SessionClock, handler: SpeechHandler) async {
        await handler(.ready(language))
        repeat {
            do {
                try await Task.sleep(for: wordDelay * 3)
                let line = nextLine(language)
                let start = clock.ms
                for piece in Self.pieces(of: line, language: language) {
                    try await Task.sleep(for: wordDelay)
                    await handler(.partial(piece, language))
                }
                try await Task.sleep(for: wordDelay)
                try Task.checkCancellation()
                await handler(.final(line, language, startMs: start, endMs: clock.ms))
            } catch { return }
        } while language == .english
    }

    /// Growing prefixes of a line, as a recognizer would report them.
    static func pieces(of line: String, language: SpokenLanguage) -> [String] {
        if language == .english {
            let words = line.split(separator: " ")
            return words.indices.map { words[...$0].joined(separator: " ") }
        }
        return stride(from: 3, to: line.count + 3, by: 3).map { String(line.prefix($0)) }
    }
}
