import AVFoundation
import Speech
import os

enum SpeechSetupError: LocalizedError {
    case microphoneDenied, recognitionUnavailable, modelNotReady, noInput

    var errorDescription: String? {
        switch self {
        case .microphoneDenied: String(localized: "Microphone access is off. You can turn it on in the Settings app.")
        case .recognitionUnavailable: String(localized: "On-device speech recognition is not available on this device.")
        case .modelNotReady: String(localized: "The speech recognition models are not ready. Prepare them on the start screen.")
        case .noInput: String(localized: "No microphone is available.")
        }
    }
}

/// Buffers are handed over once and never touched again by the sender.
private struct TimedBuffer: @unchecked Sendable {
    let buffer: AVAudioPCMBuffer
    let startMs: Int
}

/// Records from the built-in microphone and feeds the same buffers to the on-device recognizer.
/// Mutable state is confined to `queue`.
final class MicrophoneSource: SpeechSource, @unchecked Sendable {
    private static let partSeconds = 60.0

    private let queue = DispatchQueue(label: "HonyaKun.audio")
    private let engine = AVAudioEngine()
    private var clock = SessionClock()
    private var folder: URL?
    private var handler: SpeechHandler?
    private var run: RecognitionRun?
    private var isCapturing = false
    private var observer: (any NSObjectProtocol)?

    private var file: AVAudioFile?
    private var fileName = ""
    private var fileStartMs = 0
    private var fileSeconds = 0.0
    private var nextPart = 1
    private var isWritingDisabled = false

    func start(language: SpokenLanguage, audioFolder: URL?, clock: SessionClock,
               handler: @escaping SpeechHandler) async throws {
        guard await AVAudioApplication.requestRecordPermission() else { throw SpeechSetupError.microphoneDenied }
        guard SpeechTranscriber.isAvailable else { throw SpeechSetupError.recognitionUnavailable }
        guard await SpeechModels.isReady() else { throw SpeechSetupError.modelNotReady }
        if let audioFolder {
            try FileManager.default.createDirectory(at: audioFolder, withIntermediateDirectories: true)
        }
        try queue.sync {
            self.clock = clock
            self.folder = audioFolder
            self.handler = handler
            run = RecognitionRun(language: language, handler: handler)
            do {
                try startEngine()
            } catch {
                run?.finish()
                run = nil
                throw error
            }
        }
        observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
        ) { [weak self] _ in
            self?.queue.async { [weak self] in self?.restartAfterConfigurationChange() }
        }
    }

    @discardableResult
    func listen(to language: SpokenLanguage?) -> Task<Void, Never> {
        let old: RecognitionRun? = queue.sync {
            let old = run
            old?.finish()
            run = nil
            if let language, let handler, isCapturing {
                run = RecognitionRun(language: language, handler: handler)
            }
            return old
        }
        return Task { await old?.waitUntilFinished() }
    }

    func cut() { queue.sync { run }?.cut() }

    func pause() async {
        let (old, part) = queue.sync {
            stopEngine()
            let old = run
            old?.finish()
            run = nil
            return (old, closeFile())
        }
        await old?.waitUntilFinished()
        if let part { await deliver(.audioPart(part)) }
    }

    func resume(language: SpokenLanguage?) async throws {
        try queue.sync {
            guard !isCapturing else { return }
            try startEngine()
            if let language, let handler { run = RecognitionRun(language: language, handler: handler) }
        }
    }

    func stop() async {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        await pause()
    }

    private func deliver(_ event: SpeechEvent) async {
        let handler = queue.sync { self.handler }
        await handler?(event)
    }

    // MARK: Called on `queue`

    private func startEngine() throws {
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw SpeechSetupError.noInput }
        let clock = clock
        input.installTap(onBus: 0, bufferSize: 4096, format: format) { [weak self] buffer, _ in
            let startMs = clock.ms - Int(Double(buffer.frameLength) / format.sampleRate * 1000)
            let timed = TimedBuffer(buffer: buffer, startMs: max(0, startMs))
            self?.queue.async { [weak self] in self?.consume(timed) }
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            throw error
        }
        isCapturing = true
    }

    private func stopEngine() {
        guard isCapturing else { return }
        isCapturing = false
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
    }

    private func consume(_ timed: TimedBuffer) {
        guard isCapturing else { return }
        write(timed)
        run?.append(timed)
    }

    /// The engine stops itself when the route changes, so capture has to begin again.
    private func restartAfterConfigurationChange() {
        guard isCapturing, !engine.isRunning else { return }
        stopEngine()
        if let part = closeFile() { emit(.audioPart(part)) }
        let language = run?.language
        run?.finish()
        run = nil
        do {
            try startEngine()
            if let language, let handler { run = RecognitionRun(language: language, handler: handler) }
        } catch {
            emit(.problem(.audioProblem))
        }
    }

    private func emit(_ event: SpeechEvent) {
        guard let handler else { return }
        Task { await handler(event) }
    }

    private func write(_ timed: TimedBuffer) {
        guard let folder, !isWritingDisabled else { return }
        let format = timed.buffer.format
        do {
            if file == nil {
                fileName = String(format: "audio-%04d.m4a", nextPart)
                nextPart += 1
                fileStartMs = timed.startMs
                fileSeconds = 0
                file = try AVAudioFile(
                    forWriting: folder.appending(path: fileName),
                    settings: [AVFormatIDKey: kAudioFormatMPEG4AAC,
                               AVSampleRateKey: format.sampleRate,
                               AVNumberOfChannelsKey: format.channelCount],
                    commonFormat: format.commonFormat, interleaved: format.isInterleaved)
            }
            try file?.write(from: timed.buffer)
            fileSeconds += Double(timed.buffer.frameLength) / format.sampleRate
            if fileSeconds >= Self.partSeconds, let part = closeFile() { emit(.audioPart(part)) }
        } catch {
            // Keep transcribing even if audio can no longer be saved, but tell the user.
            isWritingDisabled = true
            if let part = closeFile() { emit(.audioPart(part)) }
            emit(.problem(.audioProblem))
        }
    }

    private func closeFile() -> AudioPart? {
        guard file != nil else { return nil }
        file = nil
        guard fileSeconds > 0 else { return nil }
        return AudioPart(fileName: fileName, startMs: fileStartMs, durationMs: Int(fileSeconds * 1000))
    }
}

/// One recognizer for one language. Buffers queue up while the recognizer is still starting.
private final class RecognitionRun: Sendable {
    let language: SpokenLanguage
    private let buffers: AsyncStream<TimedBuffer>.Continuation
    private let analyzer = OSAllocatedUnfairLock<SpeechAnalyzer?>(initialState: nil)
    private let task: Task<Void, Never>

    init(language: SpokenLanguage, handler: @escaping SpeechHandler) {
        self.language = language
        let (stream, continuation) = AsyncStream.makeStream(of: TimedBuffer.self)
        buffers = continuation
        let box = analyzer
        task = Task {
            do {
                try await Self.recognize(stream, language: language, analyzerBox: box, handler: handler)
            } catch {
                await handler(.problem(.recognitionProblem))
            }
        }
    }

    func append(_ buffer: TimedBuffer) { buffers.yield(buffer) }
    func finish() { buffers.finish() }
    func waitUntilFinished() async { await task.value }

    func cut() {
        guard let analyzer = analyzer.withLock({ $0 }) else { return }
        Task { try? await analyzer.finalize(through: nil) }
    }

    private static func recognize(
        _ stream: AsyncStream<TimedBuffer>, language: SpokenLanguage,
        analyzerBox: OSAllocatedUnfairLock<SpeechAnalyzer?>, handler: @escaping SpeechHandler
    ) async throws {
        let transcriber = SpeechModels.transcriber(for: language)
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
            throw SpeechSetupError.recognitionUnavailable
        }
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let (inputs, input) = AsyncStream.makeStream(of: AnalyzerInput.self)
        let offset = OSAllocatedUnfairLock<Int?>(initialState: nil)

        let results = Task {
            for try await result in transcriber.results {
                let text = String(result.text.characters)
                let base = offset.withLock { $0 } ?? 0
                if result.isFinal {
                    let start = base + milliseconds(result.range.start)
                    let end = base + milliseconds(result.range.end)
                    await handler(.final(text, language, startMs: start, endMs: max(start, end)))
                } else {
                    await handler(.partial(text, language))
                }
            }
        }
        do {
            try await analyzer.start(inputSequence: inputs)
            analyzerBox.withLock { $0 = analyzer }
            await handler(.ready(language))

            let converter = BufferConverter(output: format)
            for await timed in stream {
                offset.withLock { if $0 == nil { $0 = timed.startMs } }
                input.yield(AnalyzerInput(buffer: try converter.convert(timed.buffer)))
            }
            input.finish()
            try await analyzer.finalizeAndFinishThroughEndOfInput()
            try await results.value
        } catch {
            input.finish()
            await analyzer.cancelAndFinishNow()
            results.cancel()
            throw error
        }
    }

    private static func milliseconds(_ time: CMTime) -> Int {
        time.isNumeric ? Int(time.seconds * 1000) : 0
    }
}

private final class BufferConverter {
    private let output: AVAudioFormat
    private var converter: AVAudioConverter?

    init(output: AVAudioFormat) { self.output = output }

    func convert(_ buffer: AVAudioPCMBuffer) throws -> AVAudioPCMBuffer {
        if buffer.format == output { return buffer }
        if converter == nil || converter?.inputFormat != buffer.format {
            converter = AVAudioConverter(from: buffer.format, to: output)
            converter?.primeMethod = .none
        }
        let capacity = AVAudioFrameCount(
            (Double(buffer.frameLength) * output.sampleRate / buffer.format.sampleRate).rounded(.up)) + 16
        guard let converter, let result = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: capacity) else {
            throw SpeechSetupError.noInput
        }
        // The input block runs synchronously inside `convert`.
        nonisolated(unsafe) var pending: AVAudioPCMBuffer? = buffer
        var failure: NSError?
        converter.convert(to: result, error: &failure) { _, status in
            guard let next = pending else {
                status.pointee = .noDataNow
                return nil
            }
            pending = nil
            status.pointee = .haveData
            return next
        }
        if let failure { throw failure }
        return result
    }
}

/// Checks and downloads the on-device speech models.
enum SpeechModels {
    enum Readiness: Equatable, Sendable { case checking, unavailable, needsDownload, downloading, ready }

    static func transcriber(for language: SpokenLanguage) -> SpeechTranscriber {
        SpeechTranscriber(locale: language.locale, transcriptionOptions: [],
                          reportingOptions: [.volatileResults], attributeOptions: [.audioTimeRange])
    }

    static func readiness() async -> Readiness {
        guard SpeechTranscriber.isAvailable else { return .unavailable }
        var result = Readiness.ready
        for language in SpokenLanguage.allCases {
            switch await AssetInventory.status(forModules: [transcriber(for: language)]) {
            case .installed: continue
            case .unsupported: return .unavailable
            case .downloading: result = .downloading
            case .supported: if result == .ready { result = .needsDownload }
            @unknown default: return .unavailable
            }
        }
        return result
    }

    static func isReady() async -> Bool { await readiness() == .ready }

    static func download() async throws {
        let modules = SpokenLanguage.allCases.map(transcriber)
        if let request = try await AssetInventory.assetInstallationRequest(supporting: modules) {
            try await request.downloadAndInstall()
        }
    }
}
