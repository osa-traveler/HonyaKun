import AVFoundation
import Observation

/// Configures the shared audio session and reports the route that is really in use.
@MainActor @Observable
final class AudioRoute {
    private(set) var inputName = "–"
    private(set) var outputName = "–"
    private(set) var hasHeadset = false
    var onChange: (() -> Void)?
    var onInterruption: ((_ began: Bool) -> Void)?

    @ObservationIgnored private var observers: [any NSObjectProtocol] = []
    private var session: AVAudioSession { .sharedInstance() }

    init() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.refresh()
                    self?.onChange?()
                }
            })
        observers.append(center.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
                guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                      let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
                MainActor.assumeIsolated { self?.onInterruption?(type == .began) }
            })
        refresh()
    }

    /// Capture uses the built-in microphone; output may go to a headset over A2DP.
    func activate(capturing: Bool) throws {
        if capturing {
            try session.setCategory(.playAndRecord, mode: .default, options: [.allowBluetoothA2DP])
        } else {
            try session.setCategory(.playback, mode: .default)
        }
        try session.setActive(true)
        if capturing, let builtIn = session.availableInputs?.first(where: { $0.portType == .builtInMic }) {
            try session.setPreferredInput(builtIn)
        }
        refresh()
    }

    func deactivate() {
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
        refresh()
    }

    /// Returns true only if the current route confirms that sound will leave the iPhone speaker.
    func useSpeaker() -> Bool {
        if session.category == .playAndRecord { try? session.overrideOutputAudioPort(.speaker) }
        refresh()
        return session.currentRoute.outputs.map(\.portType) == [.builtInSpeaker]
    }

    func restoreOutput() {
        if session.category == .playAndRecord { try? session.overrideOutputAudioPort(.none) }
        refresh()
    }

    func refresh() {
        let route = session.currentRoute
        inputName = route.inputs.first?.portName ?? "–"
        outputName = route.outputs.first?.portName ?? "–"
        let headsets: Set<AVAudioSession.Port> = [.bluetoothA2DP, .bluetoothLE, .bluetoothHFP, .headphones]
        hasHeadset = !route.outputs.isEmpty && route.outputs.allSatisfy { headsets.contains($0.portType) }
    }
}
