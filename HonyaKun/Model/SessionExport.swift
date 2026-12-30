import Foundation

enum SessionExport {
    static func markdown(_ session: Session) -> String {
        var lines = ["# \(session.title)", ""]
        let style = Date.ISO8601FormatStyle(timeZoneSeparator: .colon,
                                            timeZone: TimeZone(identifier: session.timeZoneID) ?? .current)
        lines.append("\(session.startedAt.formatted(style)) (\(session.timeZoneID)), \(timeText(session.durationMs))")
        for segment in session.segments {
            lines.append("")
            let mark = session.isBookmarked(segment) ? " ★" : ""
            lines.append("**\(session.clockText(segment.startMs, seconds: true))** (\(timeText(segment.startMs))) \(segment.mode.title)\(mark)")
            lines.append("")
            lines.append(segment.original)
            if let translation = segment.translation {
                lines.append("")
                lines.append("> \(translation)")
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    static func temporaryFolder(for id: UUID) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "Export-\(id.uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// Writes both formats to a temporary folder for the share sheet.
    static func write(_ session: Session) throws -> [URL] {
        let folder = try temporaryFolder(for: session.id)
        let markdownURL = folder.appending(path: "HonyaKun.md")
        let jsonURL = folder.appending(path: "HonyaKun.json")
        try Data(markdown(session).utf8).write(to: markdownURL, options: [.atomic, .completeFileProtection])
        try SessionStore.encoder.encode(session).write(to: jsonURL, options: [.atomic, .completeFileProtection])
        return [markdownURL, jsonURL]
    }

    static func removeTemporaryFiles(for id: UUID) {
        try? FileManager.default.removeItem(at: FileManager.default.temporaryDirectory.appending(path: "Export-\(id.uuidString)"))
    }
}
