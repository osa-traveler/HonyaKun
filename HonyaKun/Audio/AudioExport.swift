@preconcurrency import AVFoundation

/// Joins a session's short audio files into one M4A that keeps the session's timing.
enum AudioExport {
    enum Failure: LocalizedError {
        case noAudio
        var errorDescription: String? { String(localized: "There is no audio to export.") }
    }

    /// Pauses and left-out parts become silence, so times in the transcript still match the file.
    static func write(_ session: Session, folder: URL, includesMemos: Bool) async throws -> URL {
        let composition = AVMutableComposition()
        guard let track = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw Failure.noAudio
        }
        let excluded = includesMemos ? [] : session.memoRanges
        var cursor = CMTime.zero
        for part in session.audioParts.sorted(by: { $0.startMs < $1.startMs }) {
            let asset = AVURLAsset(url: folder.appending(path: part.fileName))
            guard let source = try await asset.loadTracks(withMediaType: .audio).first else { continue }
            let available = try await source.load(.timeRange)
            for kept in subtract(excluded, from: part.startMs..<part.endMs) {
                let offset = time(kept.lowerBound - part.startMs)
                let wanted = CMTimeRange(start: available.start + offset, duration: time(kept.count))
                let range = wanted.intersection(available)
                guard range.duration > .zero else { continue }
                // Files can overlap by a few milliseconds; inserting earlier would push audio out of place.
                let start = max(cursor, time(kept.lowerBound))
                if start > cursor { track.insertEmptyTimeRange(CMTimeRange(start: cursor, end: start)) }
                try track.insertTimeRange(range, of: source, at: start)
                cursor = start + range.duration
            }
        }
        guard cursor > .zero, let export = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetAppleM4A) else {
            throw Failure.noAudio
        }
        let output = try SessionExport.temporaryFolder(for: session.id).appending(path: "HonyaKun.m4a")
        try? FileManager.default.removeItem(at: output)
        try await export.export(to: output, as: .m4a)
        try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: output.path)
        return output
    }

    static func subtract(_ excluded: [Range<Int>], from range: Range<Int>) -> [Range<Int>] {
        excluded.reduce([range]) { kept, cut in
            kept.flatMap { piece -> [Range<Int>] in
                guard piece.overlaps(cut) else { return [piece] }
                return [piece.lowerBound..<max(piece.lowerBound, cut.lowerBound),
                        min(piece.upperBound, cut.upperBound)..<piece.upperBound].filter { !$0.isEmpty }
            }
        }
    }

    private static func time(_ ms: Int) -> CMTime { CMTime(value: CMTimeValue(ms), timescale: 1000) }
}
