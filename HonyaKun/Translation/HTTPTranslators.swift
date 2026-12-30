import Foundation

struct ClaudeTranslator: Translator {
    static let defaultModel = "claude-opus-5-6"
    var apiKey: String
    var model: String
    var timeout: TimeInterval
    var session: URLSession = .translation

    func translate(_ request: TranslationRequest) async throws -> TranslationResult {
        let body: [String: Any] = [
            "model": model,
            "max_tokens": 16000,
            // Short passages need speed more than deliberation.
            "output_config": ["effort": "low"],
            // Lets the API retry a declined passage on a model it selects.
            "fallbacks": "default",
            "system": TranslationPrompt.instructions(request.direction),
            "messages": [["role": "user", "content": TranslationPrompt.message(request)]],
        ]
        let data = try await session.postJSON(
            to: URL(string: "https://api.anthropic.com/v1/messages")!, body: body, timeout: timeout,
            headers: ["x-api-key": apiKey, "anthropic-version": "2026-10-21",
                      "anthropic-beta": "server-side-fallback-2026-07-01"])
        return try Self.parse(data)
    }

    static func parse(_ data: Data) throws -> TranslationResult {
        struct Response: Decodable {
            struct Block: Decodable { var type: String; var text: String? }
            struct Usage: Decodable { var input_tokens: Int?; var output_tokens: Int? }
            var content: [Block]
            var stop_reason: String?
            var usage: Usage?
        }
        let response = try JSONDecoder().decode(Response.self, from: data)
        if response.stop_reason == "refusal" { throw TranslationError.refused }
        let text = response.content.filter { $0.type == "text" }.compactMap(\.text).joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard response.stop_reason == "end_turn", !text.isEmpty else { throw TranslationError.incomplete }
        return TranslationResult(text: text, inputTokens: response.usage?.input_tokens,
                                 outputTokens: response.usage?.output_tokens)
    }
}

struct OpenAITranslator: Translator {
    var apiKey: String
    var model: String
    var timeout: TimeInterval
    var session: URLSession = .translation

    func translate(_ request: TranslationRequest) async throws -> TranslationResult {
        let body: [String: Any] = [
            "model": model,
            "instructions": TranslationPrompt.instructions(request.direction),
            "input": TranslationPrompt.message(request),
            // Ask the service not to keep the response for later retrieval.
            "store": false,
        ]
        let data = try await session.postJSON(
            to: URL(string: "https://api.openai.com/v1/responses")!, body: body, timeout: timeout,
            headers: ["Authorization": "Bearer \(apiKey)"])
        return try Self.parse(data)
    }

    static func parse(_ data: Data) throws -> TranslationResult {
        struct Response: Decodable {
            struct Part: Decodable { var type: String; var text: String? }
            struct Item: Decodable { var type: String; var content: [Part]? }
            struct Usage: Decodable { var input_tokens: Int?; var output_tokens: Int? }
            var status: String?
            var output: [Item]
            var usage: Usage?
        }
        let response = try JSONDecoder().decode(Response.self, from: data)
        let parts = response.output.filter { $0.type == "message" }.flatMap { $0.content ?? [] }
        if parts.contains(where: { $0.type == "refusal" }) { throw TranslationError.refused }
        let text = parts.filter { $0.type == "output_text" }.compactMap(\.text).joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard response.status == "completed", !text.isEmpty else { throw TranslationError.incomplete }
        return TranslationResult(text: text, inputTokens: response.usage?.input_tokens,
                                 outputTokens: response.usage?.output_tokens)
    }
}

extension URLSession {
    /// Keeps no cache, cookies, or credentials on disk.
    static let translation = URLSession(configuration: .ephemeral)

    fileprivate func postJSON(to url: URL, body: [String: Any], timeout: TimeInterval,
                              headers: [String: String]) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        do {
            let (data, response) = try await data(for: request)
            switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
            case 200..<300: return data
            case 401, 403: throw TranslationError.unauthorized
            case 429: throw TranslationError.rateLimited
            case let code: throw TranslationError.http(code)
            }
        } catch let error as URLError {
            switch error.code {
            case .cancelled: throw CancellationError()
            case .timedOut: throw TranslationError.timedOut
            default: throw TranslationError.offline
            }
        }
    }
}
