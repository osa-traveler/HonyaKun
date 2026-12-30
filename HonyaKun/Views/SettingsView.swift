import SwiftUI

struct SettingsView: View {
    @Bindable var settings: TranslationSettings
    @State private var key = ""

    var body: some View {
        Form {
            Section {
                Picker("Translation", selection: $settings.provider) {
                    ForEach(Provider.allCases) { Text(verbatim: $0.name).tag($0) }
                }
            } footer: {
                switch settings.provider {
                case .off: Text("Captions stay in the original language.")
                case .mock: Text("Mock translation knows only the demo talk. It is for trying out the app and sends nothing.")
                case .claude, .openAI: Text("Text from ② and ③ is sent to this service after you allow it for a recording.")
                }
            }
            if settings.provider.sendsOutside {
                Section {
                    LabeledContent("Model") {
                        TextField("Model name", text: settings.provider == .claude ? $settings.claudeModel : $settings.openAIModel)
                            .multilineTextAlignment(.trailing)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    SecureField(settings.apiKey(for: settings.provider).isEmpty ? "API key" : "API key saved. Enter a new one to replace it", text: $key)
                        .onSubmit(saveKey)
                    Button("Save key", action: saveKey).disabled(key.isEmpty)
                    if !settings.apiKey(for: settings.provider).isEmpty {
                        Button("Remove key", role: .destructive) { settings.setAPIKey("", for: settings.provider) }
                    }
                } footer: {
                    Text("The key is stored in this iPhone's Keychain. Use a key made for testing, with a spending limit.")
                }
                Section {
                    Stepper("Timeout: \(settings.timeoutSeconds) s", value: $settings.timeoutSeconds, in: 5...60, step: 5)
                    Stepper("Limit per recording: \(settings.requestLimit)", value: $settings.requestLimit, in: 50...2000, step: 50)
                }
            }
            Section {
                Toggle("Use the demo talk", isOn: $settings.usesDemoInput)
            } footer: {
                Text("Plays a fictional talk as captions instead of using the microphone.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Settings")
        .onChange(of: settings.provider) { key = "" }
    }

    private func saveKey() {
        guard !key.isEmpty else { return }
        settings.setAPIKey(key, for: settings.provider)
        key = ""
    }
}
