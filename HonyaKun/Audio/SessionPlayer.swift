import AVFoundation
import Observation

/// Plays a saved session from any point, moving from one audio file to the next.
@MainActor @Observable
final class SessionPlayer: NSObject, AVAudioPlayerDelegate {
    private(set) var playingID: UUID?
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var remaining: [AudioPart] = []
    @ObservationIgnored private var folder = URL.temporaryDirectory

    /// Returns false when there is no audio at that time.
    func play(_ segment: Segment, in session: Session, folder: URL) -> Bool {
        stop()
        let parts = session.audioParts.sorted { $0.startMs < $1.startMs }
        guard let index = parts.firstIndex(where: { $0.startMs <= segment.startMs && segment.startMs < $0.endMs }) else { return false }
        self.folder = folder
        remaining = Array(parts[(index + 1)...])
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        try? AVAudioSession.sharedInstance().setActive(true)
        guard start(parts[index], atMs: segment.startMs - parts[index].startMs) else { return false }
        playingID = segment.id
        return true
    }

    func stop() {
        player?.stop()
        player = nil
        remaining = []
        playingID = nil
    }

    private func start(_ part: AudioPart, atMs offset: Int) -> Bool {
        guard let player = try? AVAudioPlayer(contentsOf: folder.appending(path: part.fileName)) else { return false }
        player.delegate = self
        player.currentTime = Double(offset) / 1000
        self.player = player
        return player.play()
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            if remaining.isEmpty || !start(remaining.removeFirst(), atMs: 0) { stop() }
        }
    }
}
