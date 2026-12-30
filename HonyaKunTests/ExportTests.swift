import AVFoundation
import Foundation
import Testing
@testable import HonyaKun

struct ExportTests {
    @Test func cutsRanges() {
        #expect(AudioExport.subtract([20..<30, 90..<200], from: 0..<100) == [0..<20, 30..<90])
        #expect(AudioExport.subtract([0..<100], from: 10..<20).isEmpty)
        #expect(AudioExport.subtract([], from: 10..<20) == [10..<20])
    }

    @Test func readsRecordingsFromTheFirstVersion() throws {
        let json = #"{"id":"6F1B9F0E-0000-4000-8000-000000000001","title":"Old","startedAt":"2026-12-30T01:00:00Z","timeZoneID":"Asia/Tokyo","keepsAudio":true,"allowsSending":false,"durationMs":9000,"segments":[],"bookmarks":[],"audioParts":[],"events":[],"sends":[]}"#
        let session = try SessionStore.decoder.decode(Session.self, from: Data(json.utf8))
        #expect(session.modeChanges == nil)
        #expect(session.clockText(60_000) == "10:01")
    }

    @Test func memoRangesFollowModeChanges() {
        var session = Session(title: "", startedAt: .now, keepsAudio: true, allowsSending: false)
        session.durationMs = 9_000
        session.modeChanges = [ModeChange(ms: 0, mode: .recordEnglish), ModeChange(ms: 2_000, mode: .japaneseMemo),
                               ModeChange(ms: 3_000, mode: .hearJapanese), ModeChange(ms: 8_000, mode: .japaneseMemo)]
        #expect(session.memoRanges == [2_000..<3_000, 8_000..<9_000])
    }

    @Test func risksDependOnTheSituation() {
        #expect(RecordingRisk.find(freeBytes: 10, battery: 0.1, isCharging: false, keepsAudio: true) == [.lowStorage, .lowBattery])
        #expect(RecordingRisk.find(freeBytes: 10, battery: 0.1, isCharging: true, keepsAudio: false).isEmpty)
        #expect(RecordingRisk.find(freeBytes: nil, battery: -1, isCharging: false, keepsAudio: true).isEmpty)
    }

    /// Two tones with a pause between them; the memo in the first one must come out silent.
    @Test func exportKeepsTimingAndSilencesMemos() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "Audio-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try writeTone(to: folder.appending(path: "a.m4a"), seconds: 3)
        try writeTone(to: folder.appending(path: "b.m4a"), seconds: 2)
        var session = Session(title: "", startedAt: .now, keepsAudio: true, allowsSending: false)
        session.durationMs = 7_000
        session.audioParts = [AudioPart(fileName: "a.m4a", startMs: 0, durationMs: 3_000),
                              AudioPart(fileName: "b.m4a", startMs: 5_000, durationMs: 2_000)]
        session.modeChanges = [ModeChange(ms: 0, mode: .recordEnglish), ModeChange(ms: 1_000, mode: .japaneseMemo),
                               ModeChange(ms: 2_000, mode: .recordEnglish)]

        let url = try await AudioExport.write(session, folder: folder, includesMemos: false)
        let quiet = try loudness(url)
        #expect(abs(quiet.seconds - 7) < 0.2)
        #expect(quiet.at(0.5) > 0.1)
        #expect(quiet.at(1.5) < 0.01)
        #expect(quiet.at(2.5) > 0.1)
        #expect(quiet.at(4) < 0.01)
        #expect(quiet.at(6) > 0.1)

        let full = try loudness(try await AudioExport.write(session, folder: folder, includesMemos: true))
        #expect(full.at(1.5) > 0.1)
    }

    private func writeTone(to url: URL, seconds: Double) throws {
        let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!
        let frames = AVAudioFrameCount(seconds * 48_000)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        for i in 0..<Int(frames) { buffer.floatChannelData![0][i] = 0.5 * sin(Float(i) * 2 * .pi * 440 / 48_000) }
        let file = try AVAudioFile(forWriting: url, settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 1])
        try file.write(from: buffer)
    }

    private struct Loudness {
        var samples: [Float]
        var rate: Double
        var seconds: Double { Double(samples.count) / rate }
        /// Peak within 0.1 s of the given time.
        func at(_ second: Double) -> Float {
            let range = Int((second - 0.1) * rate)..<Int((second + 0.1) * rate)
            return samples[range.clamped(to: samples.indices)].map(abs).max() ?? 0
        }
    }

    private func loudness(_ url: URL) throws -> Loudness {
        let file = try AVAudioFile(forReading: url)
        let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
        try file.read(into: buffer)
        let samples = Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
        return Loudness(samples: samples, rate: file.processingFormat.sampleRate)
    }
}
