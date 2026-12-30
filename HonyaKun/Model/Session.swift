import Foundation

enum SpokenLanguage: String, Codable, Sendable, CaseIterable {
    case english = "en-US"
    case japanese = "ja-JP"

    var locale: Locale { Locale(identifier: rawValue) }
}

enum Mode: String, Codable, Sendable, CaseIterable {
    case recordEnglish
    case hearJapanese
    case sayEnglish
    case japaneseMemo

    var isListening: Bool { self == .recordEnglish || self == .hearJapanese }
    var language: SpokenLanguage { isListening ? .english : .japanese }
}

/// One finalized passage on the session timeline.
struct Segment: Codable, Identifiable, Sendable, Equatable {
    enum TranslationState: String, Codable, Sendable {
        /// The mode does not translate.
        case none
        case pending
        case translated
        /// The request failed. The user can ask for a retry.
        case failed
        /// Translation was off or not permitted.
        case blocked
        /// Speech from ③ that the user never finished. It was not sent.
        case draft
    }

    var id = UUID()
    var mode: Mode
    var language: SpokenLanguage
    var original: String
    var translation: String?
    var state: TranslationState
    var startMs: Int
    var endMs: Int
    /// Increases whenever the original changes, so stale responses can be rejected.
    var revision = 1
}

struct Bookmark: Codable, Identifiable, Sendable, Equatable {
    var id = UUID()
    var ms: Int
}

struct AudioPart: Codable, Sendable, Equatable {
    var fileName: String
    var startMs: Int
    var durationMs: Int
    var endMs: Int { startMs + durationMs }
}

struct TimelineEvent: Codable, Sendable, Equatable {
    enum Kind: String, Codable, Sendable {
        case paused, resumed, interrupted, routeChanged, audioProblem, recognitionProblem, sendingTurnedOff, recovered
    }
    var ms: Int
    var kind: Kind
}

/// A record of one outside request. It never contains the text itself.
struct SendRecord: Codable, Sendable, Equatable {
    var ms: Int
    var provider: String
    var model: String
    var latencyMs: Int
    var inputTokens: Int?
    var outputTokens: Int?
    var succeeded: Bool
}

struct ModeChange: Codable, Sendable, Equatable {
    var ms: Int
    var mode: Mode
}

struct Session: Codable, Identifiable, Sendable, Equatable {
    var id = UUID()
    var title: String
    var startedAt: Date
    var timeZoneID = TimeZone.current.identifier
    var keepsAudio: Bool
    var allowsSending: Bool
    var durationMs = 0
    var endedAt: Date?
    var segments: [Segment] = []
    var bookmarks: [Bookmark] = []
    var audioParts: [AudioPart] = []
    var events: [TimelineEvent] = []
    var sends: [SendRecord] = []
    // Optional because recordings made by version 0.1.0 do not have them.
    var device: RecordingDevice?
    var modeChanges: [ModeChange]?

    /// The time on the clock where the recording was made.
    func clockText(_ ms: Int, seconds: Bool = false) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: timeZoneID) ?? .current
        let parts = calendar.dateComponents([.hour, .minute, .second], from: startedAt.addingTimeInterval(Double(ms) / 1000))
        let text = String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
        return seconds ? text + String(format: ":%02d", parts.second ?? 0) : text
    }

    /// When ④ was selected. Older recordings are estimated widely, so no memo is left in by mistake.
    var memoRanges: [Range<Int>] {
        let end = max(durationMs, audioParts.map(\.endMs).max() ?? 0)
        if let modeChanges {
            return modeChanges.indices.compactMap { index in
                guard modeChanges[index].mode == .japaneseMemo else { return nil }
                let start = modeChanges[index].ms
                let stop = index + 1 < modeChanges.count ? modeChanges[index + 1].ms : end
                return start..<max(start, stop)
            }
        }
        return segments.indices.compactMap { index in
            guard segments[index].mode == .japaneseMemo else { return nil }
            let start = segments[..<index].last { $0.mode != .japaneseMemo }?.endMs ?? 0
            let stop = segments[(index + 1)...].first { $0.mode != .japaneseMemo }?.startMs ?? end
            return start..<max(start, stop)
        }
    }

    /// Inserts by start time, because a recognizer's tail can arrive after a newer passage.
    mutating func insert(_ segment: Segment) {
        let index = segments.lastIndex { $0.startMs <= segment.startMs }.map { $0 + 1 } ?? 0
        segments.insert(segment, at: index)
    }

    /// A bookmark belongs to the last passage that began at or before it.
    func isBookmarked(_ segment: Segment) -> Bool {
        bookmarks.contains { mark in
            segments.last { $0.startMs <= mark.ms }?.id == segment.id
        }
    }

    func matches(_ query: String) -> Bool {
        title.localizedCaseInsensitiveContains(query) || segments.contains { $0.matches(query) }
    }
}

extension Segment {
    func matches(_ query: String) -> Bool {
        original.localizedCaseInsensitiveContains(query)
            || (translation?.localizedCaseInsensitiveContains(query) ?? false)
    }
}

/// Remembers which mode was selected when, so late results get the mode in which they were spoken.
struct ModeTimeline: Sendable {
    private(set) var entries: [(ms: Int, mode: Mode)] = []
    /// Audio buffers do not line up exactly with button presses.
    private let toleranceMs = 300

    mutating func append(ms: Int, mode: Mode) { entries.append((ms, mode)) }

    private func mode(at ms: Int, language: SpokenLanguage) -> Mode? {
        entries.last { $0.ms <= ms && $0.mode.language == language }?.mode
            ?? entries.first { $0.mode.language == language }?.mode
    }

    /// Speech that spans two modes falls back to the mode that never sends anything.
    func attribute(startMs: Int, endMs: Int, language: SpokenLanguage) -> Mode {
        let safe: Mode = language == .english ? .recordEnglish : .japaneseMemo
        let start = min(startMs + toleranceMs, max(startMs, endMs))
        let end = max(start, endMs - toleranceMs)
        guard let first = mode(at: start, language: language),
              let last = mode(at: end, language: language) else { return safe }
        return first == last ? first : safe
    }
}

/// Milliseconds since the session began. It is monotonic and keeps running while paused.
struct SessionClock: Sendable {
    private let start = ContinuousClock.now

    var ms: Int {
        let parts = (ContinuousClock.now - start).components
        return Int(parts.seconds) * 1000 + Int(parts.attoseconds / 1_000_000_000_000_000)
    }
}

func timeText(_ ms: Int) -> String {
    let seconds = max(0, ms) / 1000
    let (h, m, s) = (seconds / 3600, seconds / 60 % 60, seconds % 60)
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
}
