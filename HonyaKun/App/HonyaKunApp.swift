import SwiftUI

@main
struct HonyaKunApp: App {
    @State private var model: RecorderModel

    init() {
        let arguments = ProcessInfo.processInfo.arguments
        let isUITest = arguments.contains("-uiTest")
        let store = SessionStore(root: isUITest ? .temporaryDirectory.appending(path: "UITest-\(UUID().uuidString)") : nil)
        let settings = TranslationSettings(defaults: isUITest ? UserDefaults(suiteName: "UITest")! : .standard)
        if isUITest {
            settings.usesDemoInput = true
            settings.provider = .mock
        }
        _model = State(initialValue: RecorderModel(store: store, settings: settings))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .preferredColorScheme(.dark)
        }
    }
}

struct RootView: View {
    @Environment(RecorderModel.self) private var model
    @State private var path: [Destination] = []

    enum Destination: Hashable { case history, settings, review(UUID) }

    var body: some View {
        if model.session != nil {
            RecordView { id in path = [.review(id)] }
        } else {
            NavigationStack(path: $path) {
                StartView()
                    .navigationDestination(for: Destination.self) { destination in
                        switch destination {
                        case .history: HistoryView()
                        case .settings: SettingsView(settings: model.settings)
                        case .review(let id): ReviewView(id: id)
                        }
                    }
            }
            .tint(Theme.listen)
        }
    }
}
