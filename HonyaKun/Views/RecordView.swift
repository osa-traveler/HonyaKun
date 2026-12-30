import SwiftUI

struct RecordView: View {
    @Environment(RecorderModel.self) private var model
    let onFinish: (UUID) -> Void
    @State private var confirmsEnd = false
    @State private var isShowing = false

    var body: some View {
        VStack(spacing: 12) {
            StatusHeader()
            if let notice = model.notice { NoticeText(notice) }
            if model.phase == .reviewing {
                CheckView(isShowing: $isShowing)
            } else {
                if model.mode == .sayEnglish || model.mode == .japaneseMemo { SpeakingArea() } else { CaptionList() }
                ModeGrid { mode in
                    ModeButton(mode: mode, isSelected: model.mode == mode,
                               title: finishesSpeaking(mode) ? String(localized: "Finish speaking") : nil,
                               detail: detail(mode)) { model.select(mode) }
                }
                .disabled(model.isPaused || model.isStarting)
                .opacity(model.isPaused ? 0.5 : 1)
                tools
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
        .foregroundStyle(Theme.text)
        .sensoryFeedback(.impact, trigger: model.haptic)
        .fullScreenCover(isPresented: $isShowing) { ShowView() }
        .confirmationDialog("End this recording?", isPresented: $confirmsEnd, titleVisibility: .visible) {
            Button("End recording", role: .destructive) {
                Task { if let id = await model.finish() { onFinish(id) } }
            }
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    private func finishesSpeaking(_ mode: Mode) -> Bool { mode == .sayEnglish && model.mode == .sayEnglish }

    private func detail(_ mode: Mode) -> String? {
        if finishesSpeaking(mode) { return String(localized: "Translate into English") }
        if mode == .sayEnglish, model.hasDraft { return String(localized: "Continue your unsent draft") }
        return nil
    }

    private var tools: some View {
        HStack(spacing: 8) {
            Button("Bookmark") { model.bookmark() }
            Button(model.isPaused ? "Resume" : "Pause") { Task { await model.togglePause() } }
            Button("End") { confirmsEnd = true }
        }
        .buttonStyle(OutlineButtonStyle())
        .disabled(model.isStarting)
    }
}

/// What the app is doing, the real audio route, and where text is going.
private struct StatusHeader: View {
    @Environment(RecorderModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: activity)
                    .font(.headline)
                    .foregroundStyle(model.isPaused ? Theme.muted : model.mode?.color ?? Theme.text)
                    .accessibilityIdentifier("activity")
                Spacer()
                TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                    Text(verbatim: timeText(model.clock.ms)).font(.headline).monospacedDigit()
                }
                .accessibilityLabel("Elapsed time")
            }
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: routeText)
                Spacer()
                sending
            }
            .font(.caption)
            .foregroundStyle(Theme.muted)
        }
    }

    private var activity: String {
        if model.isStarting { return String(localized: "Starting…") }
        if model.isPaused { return String(localized: "Paused") }
        if model.phase == .reviewing { return String(localized: "Check the English") }
        return model.mode?.activity ?? String(localized: "Waiting")
    }

    private var routeText: String {
        let input = model.settings.usesDemoInput ? String(localized: "Demo talk") : model.route.inputName
        let output = model.route.hasHeadset ? model.route.outputName : String(localized: "Captions only")
        return "\(input) → \(output)"
    }

    @ViewBuilder private var sending: some View {
        let provider = model.settings.provider
        if provider.sendsOutside {
            Menu {
                Toggle("Send text for translation", isOn: Binding(
                    get: { model.session?.allowsSending ?? false },
                    set: { model.setSendingAllowed($0) }))
            } label: {
                Label(model.session?.allowsSending == true ? "Sending ②③: \(provider.name)" : "Sending off",
                      systemImage: "chevron.down")
                    .labelStyle(TrailingIconLabelStyle())
            }
        } else if provider == .mock {
            Text("Mock translation, nothing sent")
        } else {
            Text("Translation off")
        }
    }
}

private struct TrailingIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) { configuration.title; configuration.icon }
    }
}

private struct CaptionList: View {
    @Environment(RecorderModel.self) private var model

    var body: some View {
        let session = model.session
        let segments = session?.segments ?? []
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                ForEach(segments) { segment in
                    CaptionRow(segment: segment, isLatest: segment.id == segments.last?.id,
                               isBookmarked: session?.isBookmarked(segment) ?? false)
                }
                if !model.partial.isEmpty {
                    Text(verbatim: model.partial).italic().foregroundStyle(Theme.muted)
                } else if segments.isEmpty {
                    Text("Captions will appear here").foregroundStyle(Theme.muted)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 14)
        }
        .defaultScrollAnchor(.bottom)
        .overlay(alignment: .top) { Divider() }
        .overlay(alignment: .bottom) { Divider() }
        .frame(maxHeight: .infinity)
    }
}

private struct CaptionRow: View {
    @Environment(RecorderModel.self) private var model
    let segment: Segment
    let isLatest: Bool
    let isBookmarked: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 10) {
                Text(verbatim: "\(segment.mode.number) \(timeText(segment.startMs))").monospacedDigit()
                if isBookmarked { Label("Bookmark", systemImage: "bookmark.fill").foregroundStyle(Theme.speak) }
            }
            .font(.caption)
            .foregroundStyle(Theme.muted)
            if let translation = segment.translation, segment.mode == .hearJapanese {
                Text(verbatim: translation).font(isLatest ? .title2.bold() : .body.weight(.medium))
                Text(verbatim: segment.original).font(.subheadline).foregroundStyle(Theme.muted)
            } else {
                Text(verbatim: segment.original)
                if let translation = segment.translation {
                    Text(verbatim: translation).font(.subheadline).foregroundStyle(Theme.muted)
                }
            }
            state
        }
    }

    @ViewBuilder private var state: some View {
        switch segment.state {
        case .pending: Text("Translating…").font(.caption).foregroundStyle(Theme.muted)
        case .failed, .blocked:
            HStack {
                Text("Not translated").font(.caption).foregroundStyle(Theme.speak)
                if segment.mode == .hearJapanese {
                    Button("Try again") { model.retry(segment.id) }
                        .font(.caption.weight(.semibold))
                        .frame(minWidth: 44, minHeight: 44)
                }
            }
        case .draft: Text("Unsent draft").font(.caption).foregroundStyle(Theme.speak)
        case .none, .translated: EmptyView()
        }
    }
}

/// ③ while speaking, and ④. The latest heard passage stays visible for reference.
private struct SpeakingArea: View {
    @Environment(RecorderModel.self) private var model

    private var isMemo: Bool { model.mode == .japaneseMemo }

    var body: some View {
        let segments = model.session?.segments ?? []
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let heard = segments.last(where: { $0.mode.isListening }) {
                    CaptionRow(segment: heard, isLatest: false, isBookmarked: model.session?.isBookmarked(heard) ?? false)
                }
                if isMemo {
                    ForEach(segments.filter { $0.mode == .japaneseMemo }.suffix(3)) { memo in
                        CaptionRow(segment: memo, isLatest: false, isBookmarked: model.session?.isBookmarked(memo) ?? false)
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text(isMemo ? "Your memo" : "Your words").font(.footnote).foregroundStyle(Theme.speak)
                    let text = (isMemo ? "" : model.draft) + model.partial
                    if text.isEmpty {
                        Text("Speak in Japanese").font(.title2.bold()).foregroundStyle(Theme.muted)
                    } else {
                        Text(verbatim: text).font(.title.bold()).accessibilityIdentifier("spoken")
                    }
                    Text(isMemo ? "Saved on this iPhone only. Memos are never translated or sent."
                                : "Press “Finish speaking” when you are done.")
                        .font(.footnote).foregroundStyle(Theme.muted)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 14)
        }
        .defaultScrollAnchor(.bottom)
        .overlay(alignment: .top) { Divider() }
        .overlay(alignment: .bottom) { Divider() }
        .frame(maxHeight: .infinity)
    }
}

/// Checking ③ before showing it to someone.
private struct CheckView: View {
    @Environment(RecorderModel.self) private var model
    @Binding var isShowing: Bool
    @State private var text = ""
    @FocusState private var isEditing: Bool

    var body: some View {
        let segment = model.reviewed
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Your words (you can correct them)").font(.footnote).foregroundStyle(Theme.muted)
                    TextField("Your words", text: $text, axis: .vertical)
                        .focused($isEditing)
                        .font(.title3)
                        .padding(12)
                        .background(Theme.panel, in: .rect(cornerRadius: 12))
                        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.line) }
                    HStack(spacing: 8) {
                        Button("Speak again") { model.speakAgain() }
                        Button("Translate again") {
                            isEditing = false
                            model.retranslate(text)
                        }
                        .disabled(segment == nil || segment?.state == .pending)
                    }
                    .buttonStyle(OutlineButtonStyle())
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("English to show").font(.footnote).foregroundStyle(Theme.muted)
                    if let translation = segment?.translation {
                        Text(verbatim: translation).font(.title.bold()).accessibilityIdentifier("english")
                    } else if segment == nil || segment?.state == .pending {
                        ProgressView().tint(Theme.speak)
                    } else {
                        Text("Not translated").foregroundStyle(Theme.speak)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 18)
        }
        .scrollDismissesKeyboard(.interactively)
        .overlay(alignment: .top) { Divider() }
        .onChange(of: segment?.id, initial: true) { text = segment?.original ?? "" }
        VStack(spacing: 10) {
            Button("Show") { isShowing = true }
                .font(.title3)
                .buttonStyle(OutlineButtonStyle(fill: Theme.speak, foreground: .black, border: Theme.speak, minHeight: 72))
                .disabled(segment?.translation == nil || text != segment?.original)
            Button(model.isPlaying ? "Playing…" : "Play English (iPhone speaker)") { model.playEnglish() }
                .buttonStyle(OutlineButtonStyle(minHeight: 56))
                .disabled(segment?.translation == nil || text != segment?.original || model.isPlaying)
            Button("Back to listening") { model.returnToListening() }
                .buttonStyle(OutlineButtonStyle(foreground: Theme.listen, minHeight: 56))
        }
        .disabled(model.isPaused)
        if model.isPaused {
            Button("Resume") { Task { await model.togglePause() } }.buttonStyle(OutlineButtonStyle())
        }
    }
}

/// Large English on white, readable at arm's length and from the other side of a table.
private struct ShowView: View {
    @Environment(RecorderModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var isFlipped = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading) {
                Text(verbatim: model.reviewed?.translation ?? "")
                    .font(.system(size: 54, weight: .heavy))
                    .minimumScaleFactor(0.35)
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .accessibilityIdentifier("shown")
            }
            .rotationEffect(.degrees(isFlipped ? 180 : 0))
            Text(verbatim: model.reviewed?.original ?? "")
                .font(.subheadline)
                .foregroundStyle(.black.opacity(0.7))
            if let notice = model.notice { Text(verbatim: notice).font(.footnote).foregroundStyle(.black) }
            HStack(spacing: 8) {
                Button("Flip") { isFlipped.toggle() }
                Button(model.isPlaying ? "Playing…" : "Play English") { model.playEnglish() }.disabled(model.isPlaying)
            }
            .buttonStyle(OutlineButtonStyle(foreground: .black, border: .gray, minHeight: 56))
            HStack(spacing: 8) {
                Button("Close") { dismiss() }
                    .buttonStyle(OutlineButtonStyle(foreground: .black, border: .gray, minHeight: 64))
                Button("Back to listening") {
                    dismiss()
                    model.returnToListening()
                }
                .buttonStyle(OutlineButtonStyle(fill: .black, foreground: .white, border: .black, minHeight: 64))
                .accessibilityIdentifier("show.back")
            }
        }
        .padding(24)
        .background(.white)
        .preferredColorScheme(.light)
    }
}
