import Foundation
import Testing
@testable import HonyaKun

/// Lets a test speak at exact moments.
private final class FakeSource: SpeechSource, @unchecked Sendable {
    var clock = SessionClock()
    var handler: SpeechHandler?
    var listened: [SpokenLanguage?] = []
    /// Delivered as the old recognizer's tail when recognition stops.
    var tail: String?

    func start(language: SpokenLanguage, audioFolder: URL?, clock: SessionClock,
               handler: @escaping SpeechHandler) async throws {
        self.clock = clock
        self.handler = handler
        listened.append(language)
    }

    @discardableResult
    func listen(to language: SpokenLanguage?) -> Task<Void, Never> {
        listened.append(language)
        let (tail, handler, ms) = (tail, handler, clock.ms)
        self.tail = nil
        return Task {
            if let tail { await handler?(.final(tail, .japanese, startMs: ms, endMs: ms)) }
        }
    }

    func cut() {}
    func pause() async {}
    func resume(language: SpokenLanguage?) async throws { listened.append(language) }
    func stop() async {}

    @MainActor func say(_ text: String, _ language: SpokenLanguage) {
        handler?(.final(text, language, startMs: clock.ms, endMs: clock.ms))
    }
}

@MainActor
private final class FakeOutput: SpeechOutput {
    var spoken: [String] = []
    var stops = 0
    func enqueue(_ text: String, language: SpokenLanguage) { spoken.append(text) }
    func play(_ text: String, language: SpokenLanguage) async { spoken.append(text) }
    func stop() { stops += 1 }
}

/// Holds every request until the test answers it, in any order.
private actor GatedTranslator: Translator {
    private var waiting: [(TranslationRequest, CheckedContinuation<TranslationResult, any Error>)] = []
    private(set) var requests: [TranslationRequest] = []

    func translate(_ request: TranslationRequest) async throws -> TranslationResult {
        requests.append(request)
        return try await withCheckedThrowingContinuation { waiting.append((request, $0)) }
    }

    func answer(_ text: String, with result: Result<String, TranslationError>) {
        guard let index = waiting.firstIndex(where: { $0.0.text == text }) else { return }
        let (_, continuation) = waiting.remove(at: index)
        continuation.resume(with: result.map { TranslationResult(text: $0) }.mapError { $0 as any Error })
    }
}

@MainActor
private struct Fixture {
    let source = FakeSource()
    let output = FakeOutput()
    let translator = GatedTranslator()
    let settings: TranslationSettings
    let store: SessionStore
    let model: RecorderModel

    init(provider: Provider = .claude, headset: Bool = true) {
        let root = FileManager.default.temporaryDirectory.appending(path: "Test-\(UUID().uuidString)")
        settings = TranslationSettings(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        settings.provider = provider
        store = SessionStore(root: root)
        let translator = translator, source = source
        settings.makeTranslator = { _ in translator }
        model = RecorderModel(store: store, settings: settings, output: output,
                              canReadAloud: { headset }, makeSource: { source })
    }

    func start(_ mode: Mode, sending: Bool = true) async {
        await model.start(title: "Test", keepsAudio: false, allowsSending: sending, mode: mode)
    }

    var segments: [Segment] { model.session?.segments ?? [] }
}

@MainActor
private func eventually(_ condition: () async -> Bool) async -> Bool {
    for _ in 0..<300 {
        if await condition() { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return false
}

/// Lets already-scheduled work run before checking that something did not happen.
private func settle() async { try? await Task.sleep(for: .milliseconds(80)) }

@MainActor
struct RecorderModelTests {
    @Test func onlySpeechFromHearModeIsSent() async {
        let f = Fixture()
        await f.start(.recordEnglish)
        f.source.say("We tested 120 devices.", .english)
        f.model.select(.hearJapanese)
        f.source.say("Only 12 failed, not 20.", .english)
        #expect(await eventually { await f.translator.requests.count == 1 })
        f.model.select(.japaneseMemo)
        f.source.say("これは私の推測", .japanese)
        await f.translator.answer("Only 12 failed, not 20.", with: .success("12台だけ"))
        #expect(await eventually { f.segments.first { $0.mode == .hearJapanese }?.translation == "12台だけ" })
        await settle()

        let requests = await f.translator.requests
        #expect(requests.map(\.text) == ["Only 12 failed, not 20."])
        #expect(requests.first?.context == [])
        #expect(f.segments.first { $0.mode == .recordEnglish }?.state == Segment.TranslationState.none)
        #expect(f.segments.first { $0.mode == .japaneseMemo }?.state == Segment.TranslationState.none)
    }

    @Test func switchingBetweenListeningModesKeepsTheRecognizer() async {
        let f = Fixture()
        await f.start(.recordEnglish)
        f.model.select(.hearJapanese)
        f.model.select(.recordEnglish)
        #expect(f.source.listened == [.english])
    }

    @Test func translationFromAnEarlierVisitIsNotReadAloud() async {
        let f = Fixture()
        await f.start(.hearJapanese)
        f.source.say("Old", .english)
        #expect(await eventually { await f.translator.requests.count == 1 })
        f.model.select(.sayEnglish)
        f.model.select(.hearJapanese)
        await f.translator.answer("Old", with: .success("古い"))
        #expect(await eventually { f.segments.first?.state == .translated })
        #expect(f.output.spoken.isEmpty)

        f.source.say("New", .english)
        #expect(await eventually { await f.translator.requests.count == 2 })
        await f.translator.answer("New", with: .success("新しい"))
        #expect(await eventually { f.output.spoken == ["新しい"] })
    }

    @Test func nothingIsReadAloudWithoutAHeadset() async {
        let f = Fixture(headset: false)
        await f.start(.hearJapanese)
        f.source.say("Hello", .english)
        #expect(await eventually { await f.translator.requests.count == 1 })
        await f.translator.answer("Hello", with: .success("こんにちは"))
        #expect(await eventually { f.segments.first?.state == .translated })
        #expect(f.output.spoken.isEmpty)
    }

    @Test func finishingSpeechWaitsForTheLastWords() async {
        let f = Fixture()
        await f.start(.hearJapanese)
        f.model.select(.sayEnglish)
        f.source.say("その12台に", .japanese)
        f.source.tail = "試作機は含まれますか？"
        f.model.select(.sayEnglish)
        #expect(await eventually { await f.translator.requests.count == 1 })
        let request = await f.translator.requests.first
        #expect(request?.text == "その12台に試作機は含まれますか？")
        #expect(request?.direction == .japaneseToEnglish)
        f.model.returnToListening()
        #expect(f.model.mode == .hearJapanese)
        #expect(f.model.phase == .listening)
    }

    @Test func correctedTextRejectsTheOldResponse() async {
        let f = Fixture()
        await f.start(.sayEnglish)
        f.source.say("古い文", .japanese)
        f.model.select(.sayEnglish)
        #expect(await eventually { await f.translator.requests.count == 1 })
        f.model.retranslate("新しい文")
        #expect(await eventually { await f.translator.requests.count == 2 })
        await f.translator.answer("新しい文", with: .success("New text"))
        await f.translator.answer("古い文", with: .success("Old text"))
        #expect(await eventually { f.model.reviewed?.state == .translated })
        await settle()
        #expect(f.model.reviewed?.translation == "New text")
        #expect(f.model.reviewed?.revision == 2)
        #expect(f.segments.count == 1)
    }

    @Test func leavingSpeechEarlyKeepsAnUnsentDraft() async {
        let f = Fixture()
        await f.start(.sayEnglish)
        f.source.say("途中", .japanese)
        f.model.select(.recordEnglish)
        #expect(f.model.hasDraft)
        let id = await f.model.finish()
        let saved = f.store.sessions.first { $0.id == id }
        #expect(saved?.segments.map(\.state) == [.draft])
        #expect(await f.translator.requests.isEmpty)
    }

    @Test func turningSendingOffDiscardsTheQueueAndNothingIsResent() async {
        let f = Fixture()
        await f.start(.hearJapanese)
        f.source.say("One", .english)
        f.source.say("Two", .english)
        #expect(await eventually { await f.translator.requests.count == 1 })
        f.model.setSendingAllowed(false)
        await f.translator.answer("One", with: .success("1"))
        await settle()
        #expect(f.segments.map(\.state) == [.blocked, .blocked])
        f.model.setSendingAllowed(true)
        await settle()
        #expect(await f.translator.requests.count == 1)

        f.model.retry(f.segments[1].id)
        #expect(await eventually { await f.translator.requests.count == 2 })
    }

    @Test func failureMarksThePassageAndRecordingContinues() async {
        let f = Fixture()
        await f.start(.hearJapanese)
        f.source.say("One", .english)
        #expect(await eventually { await f.translator.requests.count == 1 })
        await f.translator.answer("One", with: .failure(.rateLimited))
        #expect(await eventually { f.segments.first?.state == .failed })
        f.source.say("Two", .english)
        #expect(f.segments.count == 2)
        #expect(f.model.notice != nil)
    }

    @Test func sendingIsOffUntilAllowed() async {
        let f = Fixture()
        await f.start(.hearJapanese, sending: false)
        f.source.say("Hello", .english)
        await settle()
        #expect(f.segments.first?.state == .blocked)
        #expect(await f.translator.requests.isEmpty)
        #expect(f.model.notice != nil)
    }

    @Test func manyRoundTripsNeverMixPassages() async {
        let f = Fixture()
        await f.start(.hearJapanese)
        for n in 0..<10 {
            f.source.say("E\(n)", .english)
            f.model.select(.sayEnglish)
            f.source.say("J\(n)", .japanese)
            f.model.select(.sayEnglish)
            #expect(await eventually { await f.translator.requests.contains { $0.text == "J\(n)" } })
            // The answer to ③ arrives before the older answer to ②.
            await f.translator.answer("J\(n)", with: .success("tJ\(n)"))
            #expect(await eventually { f.model.reviewed?.translation == "tJ\(n)" })
            f.model.returnToListening()
            #expect(await eventually { await f.translator.requests.contains { $0.text == "E\(n)" } })
            await f.translator.answer("E\(n)", with: .success("tE\(n)"))
        }
        #expect(await eventually { f.segments.allSatisfy { $0.state == .translated } })
        #expect(f.segments.count == 20)
        #expect(f.segments.allSatisfy { $0.translation == "t\($0.original)" })
        #expect(f.output.spoken.isEmpty)
    }
}

struct ModeTimelineTests {
    private var timeline: ModeTimeline {
        var timeline = ModeTimeline()
        timeline.append(ms: 0, mode: .recordEnglish)
        timeline.append(ms: 10_000, mode: .hearJapanese)
        timeline.append(ms: 20_000, mode: .sayEnglish)
        timeline.append(ms: 30_000, mode: .japaneseMemo)
        return timeline
    }

    @Test(arguments: [
        (2_000, 5_000, SpokenLanguage.english, Mode.recordEnglish),
        (9_900, 12_000, .english, .hearJapanese),
        (8_000, 12_000, .english, .recordEnglish),
        (18_000, 20_100, .english, .hearJapanese),
        (21_000, 25_000, .japanese, .sayEnglish),
        (28_000, 33_000, .japanese, .japaneseMemo),
    ])
    func attributes(start: Int, end: Int, language: SpokenLanguage, expected: Mode) {
        #expect(timeline.attribute(startMs: start, endMs: end, language: language) == expected)
    }
}

@MainActor
struct StorageTests {
    private func temporaryRoot() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "Store-\(UUID().uuidString)")
    }

    private var sample: Session {
        var session = Session(title: "Talk", startedAt: Date(timeIntervalSince1970: 1_800_000_000),
                              timeZoneID: "Asia/Tokyo", keepsAudio: true, allowsSending: false)
        session.insert(Segment(mode: .hearJapanese, language: .english, original: "Later", translation: "あと",
                               state: .translated, startMs: 5_000, endMs: 6_000))
        session.insert(Segment(mode: .recordEnglish, language: .english, original: "Earlier",
                               state: .none, startMs: 1_000, endMs: 2_000))
        session.bookmarks = [Bookmark(ms: 5_500)]
        return session
    }

    @Test func reloadsAndRecoversAnUnfinishedSession() {
        let root = temporaryRoot()
        SessionStore(root: root).save(sample)
        let reloaded = SessionStore(root: root).sessions.first
        #expect(reloaded?.segments.map(\.original) == ["Earlier", "Later"])
        #expect(reloaded?.endedAt != nil)
        #expect(reloaded?.durationMs == 6_000)
        #expect(reloaded?.events.last?.kind == .recovered)
    }

    @Test func deleteRemovesTheWholeFolder() throws {
        let store = SessionStore(root: temporaryRoot())
        let session = sample
        store.save(session)
        try Data([1]).write(to: store.folder(for: session.id).appending(path: "audio-0001.m4a"))
        store.delete(session.id)
        #expect(store.sessions.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: store.folder(for: session.id).path))
    }

    @Test func markdownHasTimesTranslationsAndBookmarks() {
        let text = SessionExport.markdown(sample)
        // 1_800_000_000 is 17:00:00 in Tokyo.
        #expect(text.contains("**17:00:05** (00:05)"))
        #expect(text.contains("★"))
        #expect(text.contains("> あと"))
    }
}

struct TranslatorParsingTests {
    @Test func readsClaudeText() throws {
        let json = #"{"content":[{"type":"thinking","thinking":""},{"type":"text","text":" 12台 "}],"stop_reason":"end_turn","usage":{"input_tokens":9,"output_tokens":3}}"#
        #expect(try ClaudeTranslator.parse(Data(json.utf8)) == TranslationResult(text: "12台", inputTokens: 9, outputTokens: 3))
    }

    @Test func rejectsRefusedOrTruncatedClaudeText() {
        #expect(throws: TranslationError.refused) {
            try ClaudeTranslator.parse(Data(#"{"content":[],"stop_reason":"refusal"}"#.utf8))
        }
        #expect(throws: TranslationError.incomplete) {
            try ClaudeTranslator.parse(Data(#"{"content":[{"type":"text","text":"half"}],"stop_reason":"max_tokens"}"#.utf8))
        }
    }

    @Test func readsOpenAIText() throws {
        let json = #"{"status":"completed","output":[{"type":"reasoning"},{"type":"message","content":[{"type":"output_text","text":"Hello"}]}]}"#
        #expect(try OpenAITranslator.parse(Data(json.utf8)).text == "Hello")
    }
}
