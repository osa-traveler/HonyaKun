import SwiftUI

struct StartView: View {
    @Environment(RecorderModel.self) private var model
    @State private var title = StartView.suggestedTitle()
    @AppStorage("keepsAudio") private var keepsAudio = true
    @State private var allowsSending = false
    @State private var readiness = SpeechModels.Readiness.checking
    @State private var downloadError: String?
    @State private var risks: [RecordingRisk] = []
    @Environment(\.scenePhase) private var scenePhase

    private var settings: TranslationSettings { model.settings }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Title (you can change it later)").font(.footnote).foregroundStyle(Theme.muted)
                    TextField("Title", text: $title)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 48)
                        .background(Theme.panel, in: .rect(cornerRadius: 12))
                        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.line) }
                }
                toggles
                VStack(spacing: 10) {
                    status("Input", settings.usesDemoInput ? String(localized: "Demo talk") : String(localized: "iPhone microphone"))
                    status("Reading aloud", model.route.hasHeadset ? model.route.outputName : String(localized: "Captions only (no headset)"))
                    status("Translation", settings.provider.name)
                    if !settings.usesDemoInput { recognitionStatus }
                }
                .padding(.vertical, 14)
                .overlay(alignment: .top) { Divider() }
                .overlay(alignment: .bottom) { Divider() }
                if let notice = model.notice { NoticeText(notice) }
                ForEach(risks, id: \.self) { NoticeText($0.message) }
                Text("Pick a mode to start").font(.subheadline.weight(.semibold))
                ModeGrid { mode in
                    ModeButton(mode: mode) {
                        Task {
                            await model.start(title: title.isEmpty ? Self.suggestedTitle() : title,
                                              keepsAudio: keepsAudio, allowsSending: allowsSending, mode: mode)
                        }
                    }
                }
                .disabled(model.isStarting || (!settings.usesDemoInput && readiness != .ready))
            }
            .padding(16)
        }
        .background(Theme.background)
        .navigationTitle("New recording")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink(value: RootView.Destination.history) { Label("History", systemImage: "clock") }
            }
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink(value: RootView.Destination.settings) { Label("Settings", systemImage: "gearshape") }
            }
        }
        .onChange(of: scenePhase, initial: true) { checkRisks() }
        .onChange(of: keepsAudio) { checkRisks() }
        .task(id: settings.usesDemoInput) {
            checkRisks()
            model.route.refresh()
            readiness = await SpeechModels.readiness()
        }
    }

    private func checkRisks() {
        risks = RecordingRisk.current(keepsAudio: keepsAudio && !settings.usesDemoInput)
    }

    private var toggles: some View {
        VStack(spacing: 14) {
            Toggle(isOn: $keepsAudio) {
                explained("Keep audio", settings.usesDemoInput ? "The demo talk has no audio to keep" : "When off, only text is kept")
            }
            .disabled(settings.usesDemoInput)
            Toggle(isOn: $allowsSending) {
                explained("Send text for translation",
                          settings.provider.sendsOutside
                              ? "Only ② and ③ are sent to \(settings.provider.name)"
                              : "Not needed: nothing leaves this iPhone")
            }
            .disabled(!settings.provider.sendsOutside)
        }
        .tint(Theme.listen)
    }

    private func explained(_ title: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.body.weight(.semibold))
            Text(detail).font(.caption).foregroundStyle(Theme.muted)
        }
    }

    private func status(_ label: LocalizedStringKey, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).foregroundStyle(Theme.muted)
            Spacer()
            Text(verbatim: value).multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
    }

    @ViewBuilder private var recognitionStatus: some View {
        switch readiness {
        case .checking: status("Speech recognition", String(localized: "Checking…"))
        case .ready: status("Speech recognition", String(localized: "English and Japanese are ready"))
        case .downloading: status("Speech recognition", String(localized: "Downloading…"))
        case .unavailable: status("Speech recognition", String(localized: "Not available on this device"))
        case .needsDownload:
            status("Speech recognition", String(localized: "Download needed"))
            Button("Download speech models") { Task { await download() } }
                .buttonStyle(OutlineButtonStyle())
        }
        if let downloadError { NoticeText(downloadError) }
    }

    private func download() async {
        readiness = .downloading
        downloadError = nil
        do { try await SpeechModels.download() } catch { downloadError = error.localizedDescription }
        readiness = await SpeechModels.readiness()
    }

    private static func suggestedTitle() -> String {
        String(localized: "Recording, \(Date.now.formatted(date: .abbreviated, time: .shortened))")
    }
}

struct NoticeText: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Label { Text(verbatim: text) } icon: { Image(systemName: "exclamationmark.triangle") }
            .font(.footnote)
            .foregroundStyle(Theme.speak)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
