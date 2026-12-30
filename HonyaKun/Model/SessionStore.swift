import Foundation
import Observation

/// Stores each session in its own folder: `session.json` plus short audio files.
@MainActor @Observable
final class SessionStore {
    private(set) var sessions: [Session] = []
    private(set) var lastError: String?
    let root: URL

    init(root: URL? = nil) {
        self.root = root ?? URL.applicationSupportDirectory.appending(path: "Sessions", directoryHint: .isDirectory)
        prepareRoot()
        load()
    }

    func folder(for id: UUID) -> URL {
        root.appending(path: id.uuidString, directoryHint: .isDirectory)
    }

    func save(_ session: Session) {
        do {
            let folder = folder(for: session.id)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            // Must stay writable while the screen is locked, so `.complete` is too strict.
            try Self.encoder.encode(session).write(
                to: folder.appending(path: "session.json"),
                options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
        if let index = sessions.firstIndex(where: { $0.id == session.id }) {
            sessions[index] = session
        } else {
            sessions.insert(session, at: 0)
        }
    }

    func delete(_ id: UUID) {
        do {
            try FileManager.default.removeItem(at: folder(for: id))
            sessions.removeAll { $0.id == id }
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func prepareRoot() {
        do {
            try FileManager.default.createDirectory(
                at: root, withIntermediateDirectories: true,
                attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var url = root
            try url.setResourceValues(values)
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func load() {
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        for folder in folders {
            guard let data = try? Data(contentsOf: folder.appending(path: "session.json")),
                  var session = try? Self.decoder.decode(Session.self, from: data) else { continue }
            if session.endedAt == nil { recover(&session) }
            sessions.append(session)
        }
        sessions.sort { $0.startedAt > $1.startedAt }
    }

    /// Closes a session that the app never got to end, keeping everything saved so far.
    private func recover(_ session: inout Session) {
        let last = max(session.segments.map(\.endMs).max() ?? 0, session.audioParts.map(\.endMs).max() ?? 0)
        session.durationMs = last
        session.endedAt = session.startedAt.addingTimeInterval(Double(last) / 1000)
        session.events.append(TimelineEvent(ms: last, kind: .recovered))
        for index in session.segments.indices where session.segments[index].state == .pending {
            session.segments[index].state = .failed
        }
        if let data = try? Self.encoder.encode(session) {
            try? data.write(to: folder(for: session.id).appending(path: "session.json"),
                            options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }

    nonisolated static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }()

    nonisolated static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}
