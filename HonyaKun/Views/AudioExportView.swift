import SwiftUI

/// Audio is exported separately from text, after the user checks what it will contain.
struct AudioExportView: View {
    let session: Session
    let folder: URL
    @Environment(\.dismiss) private var dismiss
    @State private var includesMemos = false
    @State private var file: URL?
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Length", value: timeText(session.durationMs))
                    if !session.memoRanges.isEmpty {
                        Toggle("Include Japanese memos (④)", isOn: $includesMemos)
                    }
                } footer: {
                    Text("Pauses and memos you leave out become silence, so the times still match the text. Everything else is included, even nearby conversations.")
                }
                Section {
                    if let problem {
                        NoticeText(problem)
                    } else if let file {
                        ShareLink("Share audio", item: file)
                    } else {
                        HStack(spacing: 12) {
                            ProgressView()
                            Text("Preparing audio…")
                        }
                    }
                }
            }
            .navigationTitle("Export audio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Close") { dismiss() } }
        }
        .task(id: includesMemos) {
            file = nil
            problem = nil
            do {
                let url = try await AudioExport.write(session, folder: folder, includesMemos: includesMemos)
                if !Task.isCancelled { file = url }
            } catch {
                if !Task.isCancelled { problem = error.localizedDescription }
            }
        }
    }
}
