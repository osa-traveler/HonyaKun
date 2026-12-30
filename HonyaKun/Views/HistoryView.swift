import SwiftUI

struct HistoryView: View {
    @Environment(RecorderModel.self) private var model
    @State private var query = ""

    var body: some View {
        let sessions = model.store.sessions.filter { query.isEmpty || $0.matches(query) }
        List(sessions) { session in
            NavigationLink(value: RootView.Destination.review(session.id)) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: session.title).font(.headline)
                    Text(verbatim: "\(session.startedAt.formatted(date: .abbreviated, time: .shortened))  \(timeText(session.durationMs))")
                        .font(.footnote).foregroundStyle(Theme.muted)
                }
            }
            .listRowBackground(Theme.panel)
        }
        .overlay {
            if sessions.isEmpty {
                if query.isEmpty {
                    ContentUnavailableView("No recordings yet", systemImage: "waveform")
                } else {
                    ContentUnavailableView.search(text: query)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .searchable(text: $query, prompt: "Search titles and text")
        .navigationTitle("History")
    }
}

struct ReviewView: View {
    enum Filter: CaseIterable, Identifiable {
        case all, bookmarks, memos, said
        var id: Self { self }
        var title: LocalizedStringKey {
            switch self {
            case .all: "All"
            case .bookmarks: "Bookmarks"
            case .memos: "Memos"
            case .said: "Said"
            }
        }
    }

    @Environment(RecorderModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let id: UUID
    @State private var filter = Filter.all
    @State private var query = ""
    @State private var player = SessionPlayer()
    @State private var exports: [URL] = []
    @State private var confirmsDelete = false
    @State private var isRenaming = false
    @State private var isExportingAudio = false
    @State private var newTitle = ""

    var body: some View {
        if let session = model.store.sessions.first(where: { $0.id == id }) {
            content(session)
        }
    }

    private func content(_ session: Session) -> some View {
        List {
            Section {
                Picker("Filter", selection: $filter) {
                    ForEach(Filter.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            } header: {
                Text(verbatim: "\(session.startedAt.formatted(date: .abbreviated, time: .shortened))  \(timeText(session.durationMs))")
            }
            Section {
                ForEach(shown(session)) { row(for: $0, in: session) }
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(session.audioParts.isEmpty ? "No audio was kept" : "Tap a time to play from there")
                    if !session.sends.isEmpty {
                        Text("Requests sent: \(session.sends.count), average \(averageLatency(session)) s")
                    }
                    if session.events.contains(where: { $0.kind == .recovered }) {
                        Text("This recording ended unexpectedly and was recovered.")
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .searchable(text: $query, prompt: "Search this recording")
        .navigationTitle(session.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink("Export", items: exports).disabled(exports.isEmpty)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu("More", systemImage: "ellipsis") {
                    Button("Export audio", systemImage: "waveform") {
                        player.stop()
                        isExportingAudio = true
                    }
                    .disabled(session.audioParts.isEmpty)
                    Button("Rename", systemImage: "pencil") {
                        newTitle = session.title
                        isRenaming = true
                    }
                    Button("Delete", systemImage: "trash", role: .destructive) { confirmsDelete = true }
                }
            }
        }
        .sheet(isPresented: $isExportingAudio) {
            AudioExportView(session: session, folder: model.store.folder(for: session.id))
        }
        .alert("Rename", isPresented: $isRenaming) {
            TextField("Title", text: $newTitle)
            Button("Save") {
                var renamed = session
                renamed.title = newTitle.isEmpty ? session.title : newTitle
                model.store.save(renamed)
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete this recording and its audio?", isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                player.stop()
                SessionExport.removeTemporaryFiles(for: id)
                model.store.delete(id)
                dismiss()
            }
        }
        .task(id: session.title) { exports = (try? SessionExport.write(session)) ?? [] }
        .onDisappear {
            player.stop()
            SessionExport.removeTemporaryFiles(for: id)
        }
    }

    private func shown(_ session: Session) -> [Segment] {
        session.segments.filter { segment in
            let passes = switch filter {
            case .all: true
            case .bookmarks: session.isBookmarked(segment)
            case .memos: segment.mode == .japaneseMemo
            case .said: segment.mode == .sayEnglish
            }
            return passes && (query.isEmpty || segment.matches(query))
        }
    }

    private func row(for segment: Segment, in session: Session) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Button {
                if player.playingID == segment.id {
                    player.stop()
                } else {
                    _ = player.play(segment, in: session, folder: model.store.folder(for: session.id))
                }
            } label: {
                Text(verbatim: timeText(segment.startMs)).monospacedDigit().font(.subheadline)
                    .foregroundStyle(player.playingID == segment.id ? Theme.background : Theme.text)
                    .frame(minWidth: 56, minHeight: 44)
                    .background(player.playingID == segment.id ? Theme.listen : .clear, in: .rect(cornerRadius: 10))
                    .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.line) }
            }
            .buttonStyle(.plain)
            .disabled(session.audioParts.isEmpty)
            .accessibilityLabel("Play from \(timeText(segment.startMs))")
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 10) {
                    Text(verbatim: session.clockText(segment.startMs)).monospacedDigit().foregroundStyle(Theme.muted)
                    Text(verbatim: "\(segment.mode.number) \(segment.mode.title)").foregroundStyle(segment.mode.color)
                    if session.isBookmarked(segment) {
                        Label("Bookmark", systemImage: "bookmark.fill").foregroundStyle(Theme.speak)
                    }
                }
                .font(.caption.weight(.semibold))
                Text(verbatim: segment.original)
                if let translation = segment.translation {
                    Text(verbatim: translation).font(.subheadline).foregroundStyle(Theme.muted)
                }
                switch segment.state {
                case .failed, .blocked, .pending: Text("Not translated").font(.caption).foregroundStyle(Theme.speak)
                case .draft: Text("Unsent draft").font(.caption).foregroundStyle(Theme.speak)
                case .none, .translated: EmptyView()
                }
            }
            .textSelection(.enabled)
        }
        .listRowBackground(Theme.panel)
    }

    private func averageLatency(_ session: Session) -> String {
        let total = session.sends.map(\.latencyMs).reduce(0, +)
        return String(format: "%.1f", Double(total) / Double(session.sends.count) / 1000)
    }
}
