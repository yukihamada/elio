import XCTest
@testable import LocalAIAgent

/// Tests for inference backends (GroqBackend, CloudBackend, P2PBackend)
@MainActor
final class BackendTests: XCTestCase {

    // MARK: - GroqBackend Tests

    func testGroqBackendProperties() {
        let backend = GroqBackend()

        XCTAssertEqual(backend.backendId, "groq")
        XCTAssertEqual(backend.tokenCost, 1)
        XCTAssertFalse(backend.displayName.isEmpty)
    }

    func testGroqBackendInitialState() {
        let backend = GroqBackend()

        XCTAssertFalse(backend.isGenerating)
        // isReady depends on API key availability
    }

    // MARK: - CloudBackend Tests

    func testCloudBackendProperties() {
        let backend = CloudBackend()

        // backendId includes provider name, e.g., "cloud_openai"
        XCTAssertTrue(backend.backendId.hasPrefix("cloud_"))
        XCTAssertEqual(backend.tokenCost, 5)
        XCTAssertFalse(backend.displayName.isEmpty)
    }

    func testCloudBackendInitialState() {
        let backend = CloudBackend()

        XCTAssertFalse(backend.isGenerating)
    }

    func testCloudBackendSetProvider() {
        let backend = CloudBackend()

        backend.setProvider(.anthropic)
        XCTAssertEqual(backend.provider, .anthropic)

        backend.setProvider(.google)
        XCTAssertEqual(backend.provider, .google)

        backend.setProvider(.openai)
        XCTAssertEqual(backend.provider, .openai)
    }

    func testCloudBackendStopWithoutGeneration() {
        let backend = CloudBackend()

        // Should not crash when called with no active task
        backend.stopGeneration()
        XCTAssertFalse(backend.isGenerating)
    }

    // MARK: - CloudBackend reasoning-model parameter compatibility (offline)

    func testReasoningModelDetection() {
        // OpenAI o-series and gpt-5+ families are reasoning-style
        XCTAssertTrue(CloudBackend.isReasoningStyleModel("o1"))
        XCTAssertTrue(CloudBackend.isReasoningStyleModel("o1-mini"))
        XCTAssertTrue(CloudBackend.isReasoningStyleModel("o3-pro"))
        XCTAssertTrue(CloudBackend.isReasoningStyleModel("o4-mini"))
        XCTAssertTrue(CloudBackend.isReasoningStyleModel("gpt-5"))
        XCTAssertTrue(CloudBackend.isReasoningStyleModel("gpt-5.1-mini"))
        // OpenRouter-style OpenAI vendor prefix still detected
        XCTAssertTrue(CloudBackend.isReasoningStyleModel("openai/o3"))
        XCTAssertTrue(CloudBackend.isReasoningStyleModel("openai/gpt-5"))
        // Legacy chat models are not
        XCTAssertFalse(CloudBackend.isReasoningStyleModel("gpt-4o"))
        XCTAssertFalse(CloudBackend.isReasoningStyleModel("gpt-4o-mini"))
        XCTAssertFalse(CloudBackend.isReasoningStyleModel("gpt-4.1"))
        XCTAssertFalse(CloudBackend.isReasoningStyleModel("anthropic/claude-3.5-sonnet"))
        XCTAssertFalse(CloudBackend.isReasoningStyleModel("teai/auto"))
        // Non-OpenAI "reasoning" models must NOT match — they don't support
        // max_completion_tokens (e.g. DeepSeek on aggregators)
        XCTAssertFalse(CloudBackend.isReasoningStyleModel("deepseek/deepseek-reasoner"))
        XCTAssertFalse(CloudBackend.isReasoningStyleModel("somevendor/deep-reasoning-v2"))
        XCTAssertFalse(CloudBackend.isReasoningStyleModel("deepseek-r1"))
        // Other vendors' o-series-looking ids must not match either
        XCTAssertFalse(CloudBackend.isReasoningStyleModel("google/o3"))
        // Digit boundary: "o10" is not the o1 family
        XCTAssertFalse(CloudBackend.isReasoningStyleModel("o10"))
        XCTAssertFalse(CloudBackend.isReasoningStyleModel("openai/o10"))
    }

    func testReasoningModelBodyParameters() {
        var body: [String: Any] = [:]
        CloudBackend.applyGenerationParameters(
            body: &body,
            model: "gpt-5",
            settings: .default
        )
        // Reasoning models: no temperature/max_tokens, uses max_completion_tokens
        XCTAssertNil(body["temperature"])
        XCTAssertNil(body["max_tokens"])
        XCTAssertEqual(body["max_completion_tokens"] as? Int, ModelSettings.default.maxTokens)
    }

    func testLegacyModelBodyParameters() {
        var body: [String: Any] = [:]
        CloudBackend.applyGenerationParameters(
            body: &body,
            model: "gpt-4o",
            settings: .default
        )
        XCTAssertNotNil(body["temperature"])
        XCTAssertEqual(body["max_tokens"] as? Int, ModelSettings.default.maxTokens)
        XCTAssertNil(body["max_completion_tokens"])
    }

    func testNonOpenAIReasoningModelKeepsLegacyParameters() {
        var body: [String: Any] = [:]
        CloudBackend.applyGenerationParameters(
            body: &body,
            model: "deepseek/deepseek-reasoner",
            settings: .default
        )
        // DeepSeek etc. keep temperature/max_tokens — max_completion_tokens unsupported
        XCTAssertNotNil(body["temperature"])
        XCTAssertEqual(body["max_tokens"] as? Int, ModelSettings.default.maxTokens)
        XCTAssertNil(body["max_completion_tokens"])
    }

    // MARK: - CloudBackend Google URL building (offline)

    func testGoogleStreamURLStandardModel() throws {
        let url = try XCTUnwrap(CloudBackend.googleStreamURL(model: "gemini-1.5-pro"))
        XCTAssertEqual(url.scheme, "https")
        XCTAssertEqual(url.host, "generativelanguage.googleapis.com")
        XCTAssertEqual(url.path, "/v1beta/models/gemini-1.5-pro:streamGenerateContent")
        XCTAssertTrue(url.query?.contains("alt=sse") ?? false)
        // API key must never appear in the URL
        XCTAssertFalse(url.absoluteString.contains("key="))
    }

    func testGoogleStreamURLPathEncoded() throws {
        // Unicode custom model ids are percent-encoded for the path
        let url = try XCTUnwrap(CloudBackend.googleStreamURL(model: "カスタムモデル"))
        XCTAssertTrue(url.absoluteString.contains("/v1beta/models/%E3%82%AB"))
        XCTAssertEqual(url.query, "alt=sse")
    }

    func testGoogleStreamURLRejectsInvalidModelIDs() {
        // URL-structure characters would break the path/query — reject, don't force-unwrap
        XCTAssertNil(CloudBackend.googleStreamURL(model: "foo/bar"))
        XCTAssertNil(CloudBackend.googleStreamURL(model: "foo?bar"))
        XCTAssertNil(CloudBackend.googleStreamURL(model: "foo#bar"))
        XCTAssertNil(CloudBackend.googleStreamURL(model: "foo bar"))
        XCTAssertNil(CloudBackend.googleStreamURL(model: ""))
    }

    func testGoogleStreamURLUnicode() throws {
        let url = try XCTUnwrap(CloudBackend.googleStreamURL(model: "カスタムモデル"))
        XCTAssertTrue(url.absoluteString.contains("%"))
        XCTAssertTrue(url.query?.contains("alt=sse") ?? false)
        // Re-parsing the URL must yield the original model id (no double-encoding)
        XCTAssertTrue(url.path.contains("カスタムモデル"))
    }

    // MARK: - CloudBackend production SSE parsers (offline, no network)

    func testOpenAISSEParserFixture() throws {
        let fixture = """
        data: {"choices": [{"delta": {"role": "assistant"}}]}

        data: {"choices": [{"delta": {"content": "Hi"}}]}

        data: {"choices": [{"delta": {"content": " there"}}]}

        data: [DONE]

        data: {"choices": [{"delta": {"content": "IGNORED"}}]}

        """
        var full = ""
        var sawDone = false
        for line in fixture.split(separator: "\n").map(String.init) {
            // Match production: the stream stops at `data: [DONE]`, so chunks
            // after it are never parsed or appended.
            if line == "data: [DONE]" { sawDone = true; break }
            if let token = try CloudBackend.parseOpenAISSELine(line) {
                full += token
            }
        }
        XCTAssertEqual(full, "Hi there")
        XCTAssertTrue(sawDone)
    }

    func testOpenAISSEParserSkipsMalformedAndNonData() throws {
        XCTAssertNil(try CloudBackend.parseOpenAISSELine(": keep-alive"))
        XCTAssertNil(try CloudBackend.parseOpenAISSELine("event: message"))
        XCTAssertNil(try CloudBackend.parseOpenAISSELine("data: {not json"))
        XCTAssertNil(try CloudBackend.parseOpenAISSELine("data: {}"))
        XCTAssertNil(try CloudBackend.parseOpenAISSELine(""))
    }

    func testOpenAISSEParserThrowsOnErrorPayload() {
        // Error payload after HTTP 200 must surface, not silently succeed
        XCTAssertThrowsError(
            try CloudBackend.parseOpenAISSELine(
                "data: {\"error\": {\"message\": \"model overloaded\", \"type\": \"server_error\"}}"
            )
        ) { error in
            guard case InferenceError.serverError(_, let message) = error else {
                return XCTFail("expected serverError, got \(error)")
            }
            XCTAssertEqual(message, "model overloaded")
        }
    }

    func testAnthropicSSEParserFixture() throws {
        let fixture = """
        data: {"type": "message_start", "message": {"id": "msg_1"}}

        data: {"type": "content_block_delta", "delta": {"type": "text_delta", "text": "Hel"}}

        data: {"type": "content_block_delta", "delta": {"type": "text_delta", "text": "lo"}}

        data: {"type": "message_stop"}

        """
        var full = ""
        for line in fixture.split(separator: "\n").map(String.init) {
            if let text = try CloudBackend.parseAnthropicSSELine(line) {
                full += text
            }
        }
        XCTAssertEqual(full, "Hello")
    }

    func testAnthropicSSEParserThrowsOnErrorEvent() {
        XCTAssertThrowsError(
            try CloudBackend.parseAnthropicSSELine(
                "data: {\"type\": \"error\", \"error\": {\"type\": \"overloaded_error\", \"message\": \"Overloaded\"}}"
            )
        ) { error in
            guard case InferenceError.serverError = error else {
                return XCTFail("expected serverError, got \(error)")
            }
        }
    }

    func testGoogleSSEParserFixture() throws {
        // alt=sse format: one "data: {json}" line per chunk
        let fixture = """
        data: {"candidates": [{"content": {"role": "model", "parts": [{"text": "Hello"}]}}]}

        data: {"candidates": [{"content": {"role": "model", "parts": [{"text": " world"}]}}]}

        data: {"candidates": [{"content": {"role": "model", "parts": [{"text": "!"}]}, "finishReason": "STOP"}]}

        """
        var full = ""
        var chunkCount = 0
        for line in fixture.split(separator: "\n").map(String.init) {
            if let text = try CloudBackend.parseGoogleSSELine(line) {
                full += text
                chunkCount += 1
            }
        }
        XCTAssertEqual(chunkCount, 3)
        XCTAssertEqual(full, "Hello world!")
    }

    func testGoogleSSEParserSkipsNonDataAndMalformed() throws {
        XCTAssertNil(try CloudBackend.parseGoogleSSELine(": keep-alive"))
        XCTAssertNil(try CloudBackend.parseGoogleSSELine("event: message"))
        XCTAssertNil(try CloudBackend.parseGoogleSSELine("data: {not json"))
        XCTAssertNil(try CloudBackend.parseGoogleSSELine("data: {}"))
    }

    func testGoogleSSEParserThrowsOnErrorPayload() {
        // Gemini error chunk after HTTP 200 must surface, not silently succeed
        XCTAssertThrowsError(
            try CloudBackend.parseGoogleSSELine(
                "data: {\"error\": {\"code\": 503, \"message\": \"model is overloaded\", \"status\": \"UNAVAILABLE\"}}"
            )
        ) { error in
            guard case InferenceError.serverError(_, let message) = error else {
                return XCTFail("expected serverError, got \(error)")
            }
            XCTAssertEqual(message, "model is overloaded")
        }
    }

    // MARK: - P2PBackend Tests

    func testP2PBackendProperties() {
        let backend = P2PBackend()

        // Default mode is private
        XCTAssertTrue(backend.backendId.contains("p2p"))
        XCTAssertFalse(backend.displayName.isEmpty)
    }

    func testP2PBackendInitialState() {
        let backend = P2PBackend()

        XCTAssertFalse(backend.isGenerating)
        XCTAssertFalse(backend.isReady) // No server connected initially
        XCTAssertNil(backend.selectedServer)
        XCTAssertTrue(backend.availableServers.isEmpty)
        XCTAssertTrue(backend.trustedServers.isEmpty)
    }

    func testP2PBackendModeSwitch() {
        let backend = P2PBackend()

        // Test private mode
        backend.mode = .privateNetwork
        XCTAssertEqual(backend.tokenCost, 0) // Private is free
        XCTAssertEqual(backend.backendId, "private_p2p")

        // Test public mode
        backend.mode = .publicNetwork
        XCTAssertEqual(backend.tokenCost, 2) // Public costs 2 tokens
        XCTAssertEqual(backend.backendId, "public_p2p")
    }

    // MARK: - P2P Protocol Types Tests

    func testP2PStreamChunkCodable() throws {
        let chunk = P2PStreamChunk(token: "Hello", isComplete: false, fullResponse: nil)

        let encoded = try JSONEncoder().encode(chunk)
        let decoded = try JSONDecoder().decode(P2PStreamChunk.self, from: encoded)

        XCTAssertEqual(decoded.token, "Hello")
        XCTAssertFalse(decoded.isComplete)
        XCTAssertNil(decoded.fullResponse)
    }

    func testP2PStreamChunkComplete() throws {
        let chunk = P2PStreamChunk(token: "", isComplete: true, fullResponse: "Full response here")

        let encoded = try JSONEncoder().encode(chunk)
        let decoded = try JSONDecoder().decode(P2PStreamChunk.self, from: encoded)

        XCTAssertTrue(decoded.isComplete)
        XCTAssertEqual(decoded.fullResponse, "Full response here")
    }

    func testP2PErrorResponseCodable() throws {
        let error = P2PErrorResponse(error: "Test error message")

        let encoded = try JSONEncoder().encode(error)
        let decoded = try JSONDecoder().decode(P2PErrorResponse.self, from: encoded)

        XCTAssertEqual(decoded.error, "Test error message")
    }

    func testP2PServerStatsCodable() throws {
        let date = Date()
        let stats = P2PServerStats(date: date, requestsServed: 42, tokensEarned: 42)

        let encoded = try JSONEncoder().encode(stats)
        let decoded = try JSONDecoder().decode(P2PServerStats.self, from: encoded)

        XCTAssertEqual(decoded.requestsServed, 42)
        XCTAssertEqual(decoded.tokensEarned, 42)
    }

    // MARK: - P2P Server Error Tests

    func testP2PServerErrorDescriptions() {
        let backendNotReady = P2PServerError.backendNotReady
        let startFailed = P2PServerError.startFailed("Port in use")
        let connectionFailed = P2PServerError.connectionFailed

        XCTAssertNotNil(backendNotReady.errorDescription)
        XCTAssertNotNil(startFailed.errorDescription)
        XCTAssertNotNil(connectionFailed.errorDescription)

        XCTAssertTrue(startFailed.errorDescription?.contains("Port in use") ?? false)
    }

    // MARK: - ChatWebBackend Tests

    func testChatWebBackendProperties() {
        let backend = ChatWebBackend()

        XCTAssertEqual(backend.backendId, "chatweb")
        XCTAssertEqual(backend.tokenCost, 0)
        XCTAssertFalse(backend.displayName.isEmpty)
    }

    func testChatWebBackendInitialState() {
        let backend = ChatWebBackend()

        XCTAssertFalse(backend.isGenerating)
        XCTAssertTrue(backend.isReady, "ChatWebBackend should always be ready (no API key needed)")
    }

    func testChatWebBackendAuthTokenDefault() {
        let backend = ChatWebBackend()

        XCTAssertNil(backend.authToken, "Auth token should be nil by default")
    }

    func testChatWebBackendStopGeneration() {
        let backend = ChatWebBackend()

        // Should not crash when called with no active task
        backend.stopGeneration()
        XCTAssertFalse(backend.isGenerating)
    }

    // MARK: - PrivateServerManager Tests

    func testPrivateServerManagerShared() {
        let manager1 = PrivateServerManager.shared
        let manager2 = PrivateServerManager.shared
        XCTAssertTrue(manager1 === manager2, "Should return same instance")
    }

    func testPrivateServerManagerInitialState() {
        let manager = PrivateServerManager.shared

        XCTAssertFalse(manager.isRunning)
        XCTAssertEqual(manager.connectedClients, 0)
        XCTAssertNil(manager.serverAddress)
    }
}
