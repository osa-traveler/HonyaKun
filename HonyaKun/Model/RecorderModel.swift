import Foundation
import Observation

/// Runs one recording session: modes, passages, translation, and reading aloud.
@MainActor @Observable
final class RecorderModel {
    enum Phase: Equatable {
        case listening
        /// ③ is finished; the text is being checked. Recognition is stopped.
        case reviewing
    }

    private(set) var session: Session?
    private(set) var mode: Mode?
    private(set) var phase = Phase.listening
    private(set) var isPaused = false
    private(set) var isStarting = false
    private(set) var isPlaying = false
    /// Interim text for the current mode. It is never stored.
    private(set) var partial = ""
    /// ③ speech that has not been finished. It survives a visit to another mode.
    private(set) var draft = ""
    /// The passage shown while `phase` is `.reviewing`.
    private(set) var reviewID: UUID?
    var notice: String?
    /// Changes when the user should feel a tap.
    private(set) var haptic = 0

    let store: SessionStore
    let settings: TranslationSettings
    let route: AudioRoute

    @ObservationIgnored private let makeSource: (() -> any SpeechSource)?
    @ObservationIgnored private let output: any SpeechOutput
    @ObservationIgnored private let canReadAloud: (() -> Bool)?
    @ObservationIgnored private var source: (any SpeechSource)?
    @ObservationIgnored private(set) var clock = SessionClock()
    @ObservationIgnored private var timeline = ModeTimeline()
    @ObservationIgnored private var lastListening: Mode?
    /// Identifies one visit to a mode, so translations from an earlier visit are never read aloud.
    @ObservationIgnored private var visit = 0
    @ObservationIgnored private var visits: [UUID: Int] = [:]
    @ObservationIgnored private var draftStartMs: Int?
    @ObservationIgnored private var queue: [UUID] = []
    @ObservationIgnored private var worker: Task<Void, Never>?
    @ObservationIgnored private var workerID = 0
    @ObservationIgnored private var reviewTask: Task<Void, Never>?
    @ObservationIgnored private var pausedByInterruption = false
    @ObservationIgnored private var riskTask: Task<Void, Never>?

    init(store: SessionStore, settings: TranslationSettings, route: AudioRoute = AudioRoute(),
         output: any SpeechOutput = Speaker(), canReadAloud: (() -> Bool)? = nil,
         makeSource: (() -> any SpeechSource)? = nil) {
        self.store = store
        self.settings = settings
        self.route = route
        self.output = output
        self.canReadAloud = canReadAloud
        self.makeSource = makeSource
        route.onChange = { [weak self] in self?.routeChanged() }
        route.onInterruption = { [weak self] in self?.interruption(began: $0) }
    }

    var readsAloud: Bool { canReadAloud?() ?? route.hasHeadset }
    var translationProblem: String? { settings.problem(sendingAllowed: session?.allowsSending ?? false) }
    var reviewed: Segment? { session?.segments.first { $0.id == reviewID } }
    var hasDraft: Bool { !draft.isEmpty && !(mode == .sayEnglish && phase == .listening) }

    // MARK: Session

    func start(title: String, keepsAudio: Bool, allowsSending: Bool, mode: Mode) async {
        guard session == nil, !isStarting else { return }
        isStarting = true
        defer { isStarting = false }
        let demo = settings.usesDemoInput
        var session = Session(title: title, startedAt: .now, keepsAudio: keepsAudio && !demo, allowsSending: allowsSending)
        session.device = .current
        session.modeChanges = []
        let source: any SpeechSource = if let makeSource { makeSource() } else if demo { DemoSource() } else { MicrophoneSource() }
        resetState()
        self.session = session
        self.source = source
        enter(mode)
        do {
            if makeSource == nil { try route.activate(capturing: !demo) }
            try await source.start(language: mode.language,
                                   audioFolder: session.keepsAudio ? store.folder(for: session.id) : nil,
                                   clock: clock) { [weak self] in self?.handle($0) }
            save()
            watchForRisks()
        } catch {
            store.delete(session.id)
            if makeSource == nil { route.deactivate() }
            resetState()
            self.session = nil
            self.source = nil
            notice = error.localizedDescription
        }
    }

    /// Ends the session and returns its ID for the review screen.
    func finish() async -> UUID? {
        guard session != nil, let source else { return nil }
        output.stop()
        reviewTask?.cancel()
        await source.stop()
        cancelQueue(markAs: .failed)
        if !draft.isEmpty { storeDraft(state: .draft) }
        for index in session!.segments.indices where session!.segments[index].state == .pending {
            session!.segments[index].state = .failed
        }
        session!.durationMs = clock.ms
        session!.endedAt = .now
        save()
        let id = session!.id
        if makeSource == nil { route.deactivate() }
        resetState()
        session = nil
        self.source = nil
        return id
    }

    /// Checks once a minute and reports each problem once.
    private func watchForRisks() {
        riskTask = Task {
            var reported = Set(RecordingRisk.current(keepsAudio: session?.keepsAudio ?? false))
            while true {
                do { try await Task.sleep(for: .seconds(60)) } catch { return }
                guard let session else { return }
                for risk in RecordingRisk.current(keepsAudio: session.keepsAudio) where reported.insert(risk).inserted {
                    notice = risk.message
                    haptic += 1
                }
            }
        }
    }

    private func resetState() {
        riskTask?.cancel()
        riskTask = nil
        clock = SessionClock()
        timeline = ModeTimeline()
        mode = nil
        lastListening = nil
        phase = .listening
        isPaused = false
        isPlaying = false
        partial = ""
        draft = ""
        draftStartMs = nil
        reviewID = nil
        notice = nil
        visits = [:]
        queue = []
        worker?.cancel()
        worker = nil
        pausedByInterruption = false
    }

    private func save() {
        guard let session else { return }
        store.save(session)
        if let error = store.lastError { notice = error }
    }

    // MARK: Modes

    func select(_ new: Mode) {
        guard session != nil, !isPaused, !isStarting else { return }
        if new == mode, phase == .listening {
            if new == .sayEnglish { finishSpeaking() }
            return
        }
        let needsRecognizer = phase == .reviewing || mode?.language != new.language
        output.stop()
        isPlaying = false
        reviewTask?.cancel()
        leaveReview()
        enter(new)
        if needsRecognizer { source?.listen(to: new.language) } else { source?.cut() }
    }

    private func enter(_ new: Mode) {
        visit += 1
        if new.isListening { lastListening = new }
        mode = new
        partial = ""
        notice = nil
        timeline.append(ms: clock.ms, mode: new)
        session?.modeChanges?.append(ModeChange(ms: clock.ms, mode: new))
        haptic += 1
        if new == .hearJapanese || new == .sayEnglish, let problem = translationProblem { notice = problem }
    }

    private func leaveReview() {
        phase = .listening
        reviewID = nil
    }

    /// Back from ③: returns to the previous listening mode, or waits if there was none.
    func returnToListening() {
        if let lastListening { return select(lastListening) }
        output.stop()
        isPlaying = false
        reviewTask?.cancel()
        source?.listen(to: nil)
        leaveReview()
        mode = nil
        partial = ""
        visit += 1
    }

    // MARK: ③ Say in English

    private func finishSpeaking() {
        guard let source, phase == .listening else { return }
        phase = .reviewing
        haptic += 1
        let currentVisit = visit
        reviewTask = Task {
            // Wait for the recognizer's last words before translating.
            await source.listen(to: nil).value
            guard currentVisit == visit, !Task.isCancelled else { return }
            partial = ""
            guard !draft.isEmpty else {
                notice = String(localized: "No speech was heard. Please try again.")
                phase = .listening
                source.listen(to: .japanese)
                return
            }
            reviewID = storeDraft(state: .pending)
            await translateReviewed()
        }
    }

    @discardableResult
    private func storeDraft(state: Segment.TranslationState) -> UUID {
        let start = draftStartMs ?? clock.ms
        let segment = Segment(mode: .sayEnglish, language: .japanese, original: draft, state: state,
                              startMs: start, endMs: clock.ms)
        session?.insert(segment)
        draft = ""
        draftStartMs = nil
        save()
        return segment.id
    }

    /// Speaks again from scratch. The earlier attempt stays in the record.
    func speakAgain() {
        guard phase == .reviewing, !isPaused else { return }
        output.stop()
        isPlaying = false
        reviewTask?.cancel()
        leaveReview()
        enter(.sayEnglish)
        source?.listen(to: .japanese)
    }

    func retranslate(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let id = reviewID, !text.isEmpty else { return }
        output.stop()
        isPlaying = false
        update(id) {
            if $0.original != text {
                $0.original = text
                $0.revision += 1
            }
            $0.translation = nil
            $0.state = .pending
        }
        reviewTask?.cancel()
        reviewTask = Task { await translateReviewed() }
    }

    private func translateReviewed() async {
        guard let id = reviewID else { return }
        await translate(id, context: [])
    }

    /// Plays the English only if the route confirms the iPhone speaker.
    func playEnglish() {
        guard let text = reviewed?.translation, !isPlaying else { return }
        guard route.useSpeaker() else {
            route.restoreOutput()
            notice = String(localized: "The iPhone speaker could not be confirmed, so nothing was played. Show the text instead.")
            return
        }
        isPlaying = true
        let currentVisit = visit
        Task {
            await output.play(text, language: .english)
            route.restoreOutput()
            if currentVisit == visit { isPlaying = false }
        }
    }

    // MARK: Other controls

    func bookmark() {
        guard session != nil else { return }
        session?.bookmarks.append(Bookmark(ms: clock.ms))
        haptic += 1
        save()
    }

    func togglePause() async { isPaused ? await resume() : await pause(.paused) }

    private func pause(_ kind: TimelineEvent.Kind) async {
        guard session != nil, !isPaused else { return }
        isPaused = true
        output.stop()
        isPlaying = false
        session?.events.append(TimelineEvent(ms: clock.ms, kind: kind))
        await source?.pause()
        partial = ""
        save()
    }

    private func resume() async {
        guard session != nil, isPaused else { return }
        do {
            if makeSource == nil { try route.activate(capturing: !settings.usesDemoInput) }
            try await source?.resume(language: phase == .listening ? mode?.language : nil)
            isPaused = false
            pausedByInterruption = false
            notice = nil
            session?.events.append(TimelineEvent(ms: clock.ms, kind: .resumed))
            save()
        } catch {
            notice = error.localizedDescription
        }
    }

    /// Applies at once. Everything still waiting to be sent is discarded.
    func setSendingAllowed(_ allowed: Bool) {
        guard session != nil, session?.allowsSending != allowed else { return }
        session?.allowsSending = allowed
        if !allowed {
            output.stop()
            reviewTask?.cancel()
            cancelQueue(markAs: .blocked)
            for segment in session?.segments ?? [] where segment.state == .pending {
                update(segment.id) { $0.state = .blocked }
            }
            session?.events.append(TimelineEvent(ms: clock.ms, kind: .sendingTurnedOff))
        }
        notice = nil
        save()
    }

    private func interruption(began: Bool) {
        guard session != nil else { return }
        if began {
            guard !isPaused else { return }
            pausedByInterruption = true
            notice = String(localized: "Recording was interrupted.")
            Task { await pause(.interrupted) }
        } else if pausedByInterruption {
            Task { await resume() }
        }
    }

    private func routeChanged() {
        guard session != nil, !isPlaying else { return }
        // Japanese must never move from the headset to the iPhone speaker.
        if !readsAloud { output.stop() }
        session?.events.append(TimelineEvent(ms: clock.ms, kind: .routeChanged))
    }

    // MARK: Speech events

    func handle(_ event: SpeechEvent) {
        guard session != nil else { return }
        switch event {
        case .ready(let language):
            if mode == .sayEnglish, language == .japanese { haptic += 1 }
        case .partial(let text, let language):
            if mode?.language == language, !isPaused { partial = text }
        case .final(let text, let language, let startMs, let endMs):
            if mode?.language == language { partial = "" }
            addFinal(text.trimmingCharacters(in: .whitespacesAndNewlines), language, startMs, endMs)
        case .audioPart(let part):
            session?.audioParts.append(part)
            save()
        case .problem(let kind):
            session?.events.append(TimelineEvent(ms: clock.ms, kind: kind))
            notice = kind == .audioProblem
                ? String(localized: "Audio can no longer be saved. Check the available storage.")
                : String(localized: "Speech recognition stopped. Pause and resume to try again.")
            save()
        }
    }

    private func addFinal(_ text: String, _ language: SpokenLanguage, _ startMs: Int, _ endMs: Int) {
        guard !text.isEmpty else { return }
        let spokenIn = timeline.attribute(startMs: startMs, endMs: endMs, language: language)
        if spokenIn == .sayEnglish {
            draft += text
            draftStartMs = draftStartMs ?? startMs
            return
        }
        let translates = spokenIn == .hearJapanese
        let segment = Segment(
            mode: spokenIn, language: language, original: text,
            state: !translates ? .none : translationProblem == nil ? .pending : .blocked,
            startMs: startMs, endMs: endMs)
        session?.insert(segment)
        save()
        if segment.state == .pending {
            if mode == .hearJapanese { visits[segment.id] = visit }
            queue.append(segment.id)
            pump()
        }
    }

    // MARK: Translation

    /// Sends one untranslated passage again. Only the user starts this.
    func retry(_ id: UUID) {
        guard let segment = session?.segments.first(where: { $0.id == id }),
              segment.mode == .hearJapanese, segment.state == .failed || segment.state == .blocked else { return }
        if let problem = translationProblem {
            notice = problem
            return
        }
        update(id) { $0.state = .pending }
        queue.append(id)
        pump()
    }

    private func pump() {
        guard worker == nil, !queue.isEmpty else { return }
        workerID += 1
        let id = workerID
        worker = Task {
            while !Task.isCancelled, !queue.isEmpty {
                let next = queue.removeFirst()
                await translate(next, context: context(before: next))
            }
            if workerID == id { worker = nil }
        }
    }

    private func cancelQueue(markAs state: Segment.TranslationState) {
        worker?.cancel()
        worker = nil
        workerID += 1
        for id in queue { update(id) { $0.state = state } }
        queue = []
    }

    /// Up to two preceding ② passages that were themselves allowed to be sent.
    private func context(before id: UUID) -> [String] {
        guard let segments = session?.segments, let index = segments.firstIndex(where: { $0.id == id }) else { return [] }
        return segments[..<index].filter { $0.mode == .hearJapanese && $0.state == .translated }.suffix(2).map(\.original)
    }

    private func translate(_ id: UUID, context: [String]) async {
        guard let segment = session?.segments.first(where: { $0.id == id }) else { return }
        guard translationProblem == nil, let translator = settings.translator() else {
            update(id) { $0.state = .blocked }
            notice = translationProblem
            return
        }
        let provider = settings.provider
        if provider.sendsOutside, session?.sends.count ?? 0 >= settings.requestLimit {
            update(id) { $0.state = .failed }
            notice = String(localized: "This session reached its request limit.")
            return
        }
        let request = TranslationRequest(
            text: segment.original,
            direction: segment.language == .english ? .englishToJapanese : .japaneseToEnglish, context: context)
        let started = ContinuousClock.now
        var result: TranslationResult?
        var failure: (any Error)?
        do { result = try await translator.translate(request) } catch { failure = error }

        guard session?.segments.contains(where: { $0.id == id }) == true else { return }
        if provider.sendsOutside {
            let elapsed = (ContinuousClock.now - started) / Duration.milliseconds(1)
            session?.sends.append(SendRecord(
                ms: clock.ms, provider: provider.rawValue, model: settings.model, latencyMs: Int(elapsed),
                inputTokens: result?.inputTokens, outputTokens: result?.outputTokens, succeeded: result != nil))
        }
        // Reject responses for text that was corrected or withdrawn while the request was running.
        guard let now = session?.segments.first(where: { $0.id == id }),
              now.revision == segment.revision, now.state == .pending, !Task.isCancelled else {
            save()
            return
        }
        if let result {
            update(id) {
                $0.translation = result.text
                $0.state = .translated
            }
            if mode == .hearJapanese, visits[id] == visit, !isPaused, readsAloud {
                output.enqueue(result.text, language: .japanese)
            }
        } else {
            update(id) { $0.state = .failed }
            notice = (failure as? TranslationError)?.localizedDescription
                ?? String(localized: "The passage could not be translated.")
        }
        save()
    }

    private func update(_ id: UUID, _ change: (inout Segment) -> Void) {
        guard let index = session?.segments.firstIndex(where: { $0.id == id }) else { return }
        change(&session!.segments[index])
    }
}
