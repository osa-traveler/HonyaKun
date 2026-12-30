import Foundation
import Observation
import Security

@MainActor @Observable
final class TranslationSettings {
    var provider: Provider { didSet { defaults.set(provider.rawValue, forKey: "provider") } }
    var claudeModel: String { didSet { defaults.set(claudeModel, forKey: "claudeModel") } }
    var openAIModel: String { didSet { defaults.set(openAIModel, forKey: "openAIModel") } }
    var timeoutSeconds: Int { didSet { defaults.set(timeoutSeconds, forKey: "timeoutSeconds") } }
    var requestLimit: Int { didSet { defaults.set(requestLimit, forKey: "requestLimit") } }
    var usesDemoInput: Bool { didSet { defaults.set(usesDemoInput, forKey: "usesDemoInput") } }
    /// Bumped when a key changes, because the Keychain itself is not observable.
    private var keyVersion = 0

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored var makeTranslator: ((Provider) -> (any Translator)?)?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        provider = defaults.string(forKey: "provider").flatMap(Provider.init) ?? .mock
        claudeModel = defaults.string(forKey: "claudeModel") ?? ClaudeTranslator.defaultModel
        openAIModel = defaults.string(forKey: "openAIModel") ?? ""
        timeoutSeconds = defaults.object(forKey: "timeoutSeconds") as? Int ?? 15
        requestLimit = defaults.object(forKey: "requestLimit") as? Int ?? 500
        #if targetEnvironment(simulator)
        usesDemoInput = defaults.object(forKey: "usesDemoInput") as? Bool ?? true
        #else
        usesDemoInput = defaults.object(forKey: "usesDemoInput") as? Bool ?? false
        #endif
    }

    var model: String {
        switch provider {
        case .claude: claudeModel
        case .openAI: openAIModel
        case .off, .mock: ""
        }
    }

    func apiKey(for provider: Provider) -> String {
        _ = keyVersion
        return Keychain.read(account: provider.rawValue) ?? ""
    }

    func setAPIKey(_ key: String, for provider: Provider) {
        Keychain.write(key.trimmingCharacters(in: .whitespacesAndNewlines), account: provider.rawValue)
        keyVersion += 1
    }

    /// Explains why the selected provider cannot be used, or returns nil if it can.
    func problem(sendingAllowed: Bool) -> String? {
        if provider == .off { return String(localized: "Translation is off in Settings.") }
        guard provider.sendsOutside else { return nil }
        if !sendingAllowed { return String(localized: "Sending text was not allowed for this session.") }
        if model.isEmpty { return String(localized: "Enter a model name in Settings.") }
        if makeTranslator == nil, apiKey(for: provider).isEmpty { return String(localized: "Enter an API key in Settings.") }
        return nil
    }

    func translator() -> (any Translator)? {
        if let makeTranslator { return makeTranslator(provider) }
        switch provider {
        case .off: return nil
        case .mock: return MockTranslator()
        case .claude:
            return ClaudeTranslator(apiKey: apiKey(for: .claude), model: claudeModel, timeout: Double(timeoutSeconds))
        case .openAI:
            return OpenAITranslator(apiKey: apiKey(for: .openAI), model: openAIModel, timeout: Double(timeoutSeconds))
        }
    }
}

enum Keychain {
    private static func query(_ account: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "HonyaKun.apiKey", kSecAttrAccount: account]
    }

    static func read(account: String) -> String? {
        var query = query(account)
        query[kSecReturnData] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    static func write(_ value: String, account: String) {
        SecItemDelete(query(account) as CFDictionary)
        guard !value.isEmpty else { return }
        var item = query(account)
        item[kSecValueData] = Data(value.utf8)
        item[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(item as CFDictionary, nil)
    }
}
