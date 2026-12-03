import Foundation
import Combine

/// Cloud API backend for Genius mode
/// Supports OpenAI, Anthropic, and Google AI providers
/// Token cost: 5 per message
@MainActor
final class CloudBackend: InferenceBackend, ObservableObject {
    private let keychain = KeychainManager.shared
    private var currentTask: Task<String, Error>?
    /// Monotonic generation id — guards against cross-generation state races
    /// (a stale task finishing must not clear a newer generation's state, and
    /// stale tasks must not emit tokens into a newer generation).
    private var generationID = 0
    /// Generation id of the generation that is currently allowed to emit tokens.
    private var activeTokenGeneration = 0

    @Published private(set) var isGenerating = false
    @Published var provider: CloudProvider = .openai

    var backendId: String { "cloud_\(provider.rawValue)" }
    var displayName: String { ChatMode.genius.displayName }
    var tokenCost: Int { 5 }

    var isReady: Bool {
        switch provider {
        case .openai:
            return keychain.hasAPIKey(for: .openai)
        case .anthropic:
            return keychain.hasAPIKey(for: .anthropic)
        case .google:
            return keychain.hasAPIKey(for: .google)
        case .openrouter:
            return keychain.hasAPIKey(for: .openrouter)
        case .teai:
            return keychain.hasAPIKey(for: .teai)
        }
    }

    func setProvider(_ newProvider: CloudProvider) {
        provider = newProvider
    }

    func generate(
        messages: [Message],
        systemPrompt: String,
        settings: ModelSettings,
        onToken: @escaping (String) -> Void
    ) async throws -> String {
        // A new request supersedes any previous in-flight generation so its
        // tokens can never leak into this response.
        currentTask?.cancel()
        currentTask = nil

        // Honor cancellation of the calling task before starting any work.
        try Task.checkCancellation()

        // Snapshot provider and model now so a mid-request provider/model
        // switch cannot silently reroute an in-flight generation.
        let activeProvider = provider
        let activeModel = selectedModel(for: activeProvider)

        generationID += 1
        let myGeneration = generationID
        activeTokenGeneration = myGeneration
        isGenerating = true

        // Tokens from any other (stale/cancelled) generation are suppressed.
        let guardedOnToken: (String) -> Void = { [weak self] token in
            guard let self,
                  !Task.isCancelled,
                  self.activeTokenGeneration == myGeneration else { return }
            onToken(token)
        }

        // Track the task so stopGeneration() can actually cancel it.
        let task = Task<String, Error> { [weak self] in
            guard let self else { throw InferenceError.cancelled }
            // Check parent task cancellation before starting network work.
            try Task.checkCancellation()
            switch activeProvider {
            case .openai:
                return try await self.generateOpenAI(model: activeModel, messages: messages, systemPrompt: systemPrompt, settings: settings, onToken: guardedOnToken)
            case .anthropic:
                return try await self.generateAnthropic(model: activeModel, messages: messages, systemPrompt: systemPrompt, settings: settings, onToken: guardedOnToken)
            case .google:
                return try await self.generateGoogle(model: activeModel, messages: messages, systemPrompt: systemPrompt, settings: settings, onToken: guardedOnToken)
            case .openrouter:
                return try await self.generateOpenRouter(model: activeModel, messages: messages, systemPrompt: systemPrompt, settings: settings, onToken: guardedOnToken)
            case .teai:
                return try await self.generateTeai(model: activeModel, messages: messages, systemPrompt: systemPrompt, settings: settings, onToken: guardedOnToken)
            }
        }
        currentTask = task

        defer {
            // Only clear state if this generation is still the current one —
            // a newer generation must not be disturbed by a stale defer.
            if generationID == myGeneration {
                currentTask = nil
                isGenerating = false
            }
        }

        // Cancellation of the CALLING task must propagate to the child task.
        return try await withTaskCancellationHandler {
            do {
                return try await task.value
            } catch is CancellationError {
                throw InferenceError.cancelled
            } catch let error as InferenceError {
                throw error
            } catch {
                if Task.isCancelled { throw InferenceError.cancelled }
                throw error
            }
        } onCancel: {
            task.cancel()
        }
    }

    func stopGeneration() {
        // Invalidate the current generation so late callbacks are suppressed
        // even if the task's cancellation has not been observed yet.
        generationID += 1
        activeTokenGeneration = generationID
        currentTask?.cancel()
        currentTask = nil
        isGenerating = false
    }

    /// Get selected model for a provider
    private func selectedModel(for provider: CloudProvider) -> String {
        let key = "selected_model_\(provider.rawValue)"
        return UserDefaults.standard.string(forKey: key) ?? provider.defaultModel
    }

    // MARK: - Networking

    /// Refuses redirects so API credentials cannot leak to a different host on 3xx.
    private final class NoRedirectDelegate: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest,
            completionHandler: @escaping (URLRequest?) -> Void
        ) {
            completionHandler(nil)
        }
    }

    private let sessionDelegate = NoRedirectDelegate()

    /// Ephemeral session: no cookie/cache/credential persistence, redirects refused.
    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 300
        return URLSession(configuration: config, delegate: sessionDelegate, delegateQueue: nil)
    }()

    // MARK: - Pure helpers (shared with offline tests)

    /// OpenAI reasoning model families (o-series, gpt-5+). These reject the
    /// legacy `temperature` / `max_tokens` parameters. Deliberately restricted
    /// to known OpenAI families — non-OpenAI "reasoning" models on aggregators
    /// (e.g. DeepSeek) do NOT support `max_completion_tokens`, so a generic
    /// substring match would misroute them.
    static func isReasoningStyleModel(_ model: String) -> Bool {
        let m = model.lowercased()
        // `base` is the part after the vendor prefix in an OpenRouter-style
        // "vendor/model" id; for bare ids it is the whole string.
        let parts = m.split(separator: "/", omittingEmptySubsequences: true)
        let base = parts.last.map(String.init) ?? m
        let hasVendorPrefix = parts.count > 1

        func isOpenAIReasoningFamily(_ id: String) -> Bool {
            // gpt-5, gpt-5.1, gpt5 ... (digit boundary required so gpt-4o etc. don't match)
            if id.hasPrefix("gpt-5") || id.hasPrefix("gpt5") { return true }
            // o1 / o3 / o4 followed by a non-digit boundary (o1, o1-mini, o3.5 ...)
            // — "o10" is NOT the o1 family.
            for prefix in ["o1", "o3", "o4"] {
                if id.hasPrefix(prefix) {
                    let next = id.dropFirst(prefix.count).first
                    if next == nil || next?.isNumber == false {
                        return true
                    }
                }
            }
            return false
        }

        if hasVendorPrefix {
            // Only trust the OpenAI vendor on aggregators — other vendors'
            // reasoning models use different parameter conventions.
            return parts.first == "openai" && isOpenAIReasoningFamily(base)
        }
        return isOpenAIReasoningFamily(base)
    }

    /// Apply sampling/token-limit parameters appropriate for the model family.
    static func applyGenerationParameters(
        body: inout [String: Any],
        model: String,
        settings: ModelSettings
    ) {
        if isReasoningStyleModel(model) {
            // OpenAI reasoning models: unsupported sampling params are omitted
            // and the token limit uses the newer `max_completion_tokens` field.
            body["max_completion_tokens"] = settings.maxTokens
        } else {
            body["temperature"] = Double(settings.temperature)
            body["max_tokens"] = settings.maxTokens
        }
    }

    /// Build a Gemini streaming URL without force-unwrapping arbitrary custom
    /// model IDs (which may contain unicode, `?`, `#`, `/`).
    static func googleStreamURL(model: String) -> URL? {
        // Validate first: a model id must not contain characters that would
        // break the request path or query structure.
        guard !model.isEmpty,
              model.range(of: "[/?#\\s]", options: .regularExpression) == nil else {
            return nil
        }
        // Percent-encode the model id for path use while keeping the ":"
        // separator of the :streamGenerateContent action intact. The path is
        // assigned pre-encoded via percentEncodedPath so URLComponents does
        // not double-encode it.
        var allowed = CharacterSet.urlPathAllowed
        allowed.insert(charactersIn: ":")
        guard let encodedModel = model.addingPercentEncoding(withAllowedCharacters: allowed) else {
            return nil
        }
        var components = URLComponents()
        components.scheme = "https"
        components.host = "generativelanguage.googleapis.com"
        components.percentEncodedPath = "/v1beta/models/\(encodedModel):streamGenerateContent"
        components.queryItems = [URLQueryItem(name: "alt", value: "sse")]
        return components.url
    }

    /// Extract a user-visible message from an API error payload, if present.
    /// Handles OpenAI-style (`error.message`) and Gemini-style (`error.message`,
    /// `error.status`) bodies.
    static func extractAPIErrorMessage(_ json: [String: Any]) -> String? {
        guard let error = json["error"] as? [String: Any] else { return nil }
        if let message = error["message"] as? String, !message.isEmpty {
            return message
        }
        if let status = error["status"] as? String, !status.isEmpty {
            return status
        }
        return "unknown error"
    }

    /// Parse one SSE line as an OpenAI-compatible chat completion chunk.
    /// - Returns: text delta, or `nil` for `[DONE]` / keep-alives / role-only
    ///   deltas / malformed lines. Throws on in-stream error payloads.
    static func parseOpenAISSELine(_ line: String) throws -> String? {
        guard line.hasPrefix("data: ") else { return nil }
        let payload = String(line.dropFirst(6))
        if payload == "[DONE]" { return nil }
        guard let data = payload.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        if let message = extractAPIErrorMessage(json) {
            throw InferenceError.serverError(200, message)
        }
        guard let choices = json["choices"] as? [[String: Any]],
              let delta = choices.first?["delta"] as? [String: Any],
              let content = delta["content"] as? String else {
            return nil
        }
        return content
    }

    /// Parse one SSE line as an Anthropic Messages API stream event.
    /// - Returns: text delta, or `nil` for non-text events / end of stream.
    static func parseAnthropicSSELine(_ line: String) throws -> String? {
        guard line.hasPrefix("data: ") else { return nil }
        let payload = String(line.dropFirst(6))
        guard let data = payload.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        if let message = extractAPIErrorMessage(json) {
            throw InferenceError.serverError(200, message)
        }
        if let eventType = json["type"] as? String {
            if eventType == "message_stop" { return nil }
            if eventType == "error",
               let message = extractAPIErrorMessage(json) {
                throw InferenceError.serverError(200, message)
            }
        }
        guard let delta = json["delta"] as? [String: Any],
              let text = delta["text"] as? String else {
            return nil
        }
        return text
    }

    /// Parse one SSE line as a Gemini `streamGenerateContent?alt=sse` chunk.
    /// - Returns: text delta, or `nil` for unrelated lines / chunks without text.
    static func parseGoogleSSELine(_ line: String) throws -> String? {
        guard line.hasPrefix("data: ") else { return nil }
        let payload = String(line.dropFirst(6))
        guard let data = payload.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        if let message = extractAPIErrorMessage(json) {
            throw InferenceError.serverError(200, message)
        }
        guard let candidates = json["candidates"] as? [[String: Any]],
              let content = candidates.first?["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]],
              let text = parts.first?["text"] as? String else {
            return nil
        }
        return text
    }

    // MARK: - OpenAI

    private func generateOpenAI(
        model: String,
        messages: [Message],
        systemPrompt: String,
        settings: ModelSettings,
        onToken: @escaping (String) -> Void
    ) async throws -> String {
        guard let apiKey = keychain.getAPIKey(for: .openai) else {
            throw InferenceError.apiKeyMissing
        }

        var request = URLRequest(url: URL(string: "https://api.openai.com/v1/chat/completions")!)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        var apiMessages: [[String: Any]] = [
            ["role": "system", "content": systemPrompt]
        ]
        for message in messages {
            let role = message.role == .user ? "user" : "assistant"
            apiMessages.append(["role": role, "content": message.content])
        }

        var body: [String: Any] = [
            "model": model,
            "messages": apiMessages,
            "stream": true
        ]
        CloudBackend.applyGenerationParameters(body: &body, model: model, settings: settings)

        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        return try await streamOpenAIResponse(request: request, onToken: onToken)
    }

    private func streamOpenAIResponse(request: URLRequest, onToken: @escaping (String) -> Void) async throws -> String {
        let (asyncBytes, response) = try await session.bytes(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw InferenceError.invalidResponse
        }

        if httpResponse.statusCode == 429 {
            throw InferenceError.rateLimited
        }

        guard httpResponse.statusCode == 200 else {
            throw InferenceError.serverError(httpResponse.statusCode, "OpenAI API error")
        }

        var fullResponse = ""

        for try await line in asyncBytes.lines {
            try Task.checkCancellation()

            // OpenAI signals end of stream with `data: [DONE]` — stop there so
            // any bytes a proxy may append afterwards are never emitted.
            if line == "data: [DONE]" { break }

            if let content = try CloudBackend.parseOpenAISSELine(line) {
                fullResponse += content
                await MainActor.run { onToken(content) }
            }
        }

        // An empty stream means the upstream responded 200 but sent nothing
        // usable — surface it instead of silently "succeeding".
        guard !fullResponse.isEmpty else {
            throw InferenceError.invalidResponse
        }

        return fullResponse
    }

    // MARK: - Anthropic

    private func generateAnthropic(
        model: String,
        messages: [Message],
        systemPrompt: String,
        settings: ModelSettings,
        onToken: @escaping (String) -> Void
    ) async throws -> String {
        guard let apiKey = keychain.getAPIKey(for: .anthropic) else {
            throw InferenceError.apiKeyMissing
        }

        var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        request.httpMethod = "POST"
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        var apiMessages: [[String: Any]] = []
        for message in messages {
            let role = message.role == .user ? "user" : "assistant"
            apiMessages.append(["role": role, "content": message.content])
        }

        let body: [String: Any] = [
            "model": model,
            "system": systemPrompt,
            "messages": apiMessages,
            "max_tokens": settings.maxTokens,
            "stream": true
        ]

        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        return try await streamAnthropicResponse(request: request, onToken: onToken)
    }

    private func streamAnthropicResponse(request: URLRequest, onToken: @escaping (String) -> Void) async throws -> String {
        let (asyncBytes, response) = try await session.bytes(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw InferenceError.invalidResponse
        }

        if httpResponse.statusCode == 429 {
            throw InferenceError.rateLimited
        }

        guard httpResponse.statusCode == 200 else {
            throw InferenceError.serverError(httpResponse.statusCode, "Anthropic API error")
        }

        var fullResponse = ""

        for try await line in asyncBytes.lines {
            try Task.checkCancellation()

            if let text = try CloudBackend.parseAnthropicSSELine(line) {
                fullResponse += text
                await MainActor.run { onToken(text) }
            }
        }

        guard !fullResponse.isEmpty else {
            throw InferenceError.invalidResponse
        }

        return fullResponse
    }

    // MARK: - Google

    private func generateGoogle(
        model: String,
        messages: [Message],
        systemPrompt: String,
        settings: ModelSettings,
        onToken: @escaping (String) -> Void
    ) async throws -> String {
        guard let apiKey = keychain.getAPIKey(for: .google) else {
            throw InferenceError.apiKeyMissing
        }

        // alt=sse makes streamGenerateContent emit Server-Sent Events
        // ("data: {chunk}") instead of the default chunked JSON array.
        // The API key goes in the x-goog-api-key header, never in the URL
        // (URLs end up in logs and proxies). Custom model IDs are
        // percent-encoded instead of force-unwrapped.
        guard let url = CloudBackend.googleStreamURL(model: model) else {
            throw InferenceError.invalidResponse
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        var contents: [[String: Any]] = []
        for message in messages {
            let role = message.role == .user ? "user" : "model"
            contents.append([
                "role": role,
                "parts": [["text": message.content]]
            ])
        }

        // Native systemInstruction field instead of fake user/model turn pair.
        let body: [String: Any] = [
            "systemInstruction": [
                "parts": [["text": systemPrompt]]
            ],
            "contents": contents,
            "generationConfig": [
                "temperature": Double(settings.temperature),
                "maxOutputTokens": settings.maxTokens
            ]
        ]

        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        return try await streamGoogleResponse(request: request, onToken: onToken)
    }

    // MARK: - OpenRouter (OpenAI-compatible)

    private func generateOpenRouter(
        model: String,
        messages: [Message],
        systemPrompt: String,
        settings: ModelSettings,
        onToken: @escaping (String) -> Void
    ) async throws -> String {
        guard let apiKey = keychain.getAPIKey(for: .openrouter) else {
            throw InferenceError.apiKeyMissing
        }

        var request = URLRequest(url: URL(string: "https://openrouter.ai/api/v1/chat/completions")!)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("ElioChat", forHTTPHeaderField: "X-Title")

        var apiMessages: [[String: Any]] = [
            ["role": "system", "content": systemPrompt]
        ]
        for message in messages {
            let role = message.role == .user ? "user" : "assistant"
            apiMessages.append(["role": role, "content": message.content])
        }

        var body: [String: Any] = [
            "model": model,
            "messages": apiMessages,
            "stream": true
        ]
        CloudBackend.applyGenerationParameters(body: &body, model: model, settings: settings)

        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        // OpenRouter uses OpenAI-compatible streaming format
        return try await streamOpenAIResponse(request: request, onToken: onToken)
    }

    // MARK: - teai.io (OpenAI-compatible)

    private func generateTeai(
        model: String,
        messages: [Message],
        systemPrompt: String,
        settings: ModelSettings,
        onToken: @escaping (String) -> Void
    ) async throws -> String {
        guard let apiKey = keychain.getAPIKey(for: .teai) else {
            throw InferenceError.apiKeyMissing
        }

        var request = URLRequest(url: URL(string: "https://api.teai.io/v1/chat/completions")!)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        var apiMessages: [[String: Any]] = [
            ["role": "system", "content": systemPrompt]
        ]
        for message in messages {
            let role = message.role == .user ? "user" : "assistant"
            apiMessages.append(["role": role, "content": message.content])
        }

        var body: [String: Any] = [
            "model": model,
            "messages": apiMessages,
            "stream": true
        ]
        CloudBackend.applyGenerationParameters(body: &body, model: model, settings: settings)

        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        return try await streamOpenAIResponse(request: request, onToken: onToken)
    }

    private func streamGoogleResponse(request: URLRequest, onToken: @escaping (String) -> Void) async throws -> String {
        let (asyncBytes, response) = try await session.bytes(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw InferenceError.invalidResponse
        }

        if httpResponse.statusCode == 429 {
            throw InferenceError.rateLimited
        }

        guard httpResponse.statusCode == 200 else {
            throw InferenceError.serverError(httpResponse.statusCode, "Google AI API error")
        }

        var fullResponse = ""

        // With alt=sse each chunk arrives as a standard SSE "data: {json}" line.
        for try await line in asyncBytes.lines {
            try Task.checkCancellation()

            if let text = try CloudBackend.parseGoogleSSELine(line) {
                fullResponse += text
                await MainActor.run { onToken(text) }
            }
        }

        guard !fullResponse.isEmpty else {
            throw InferenceError.invalidResponse
        }

        return fullResponse
    }
}
