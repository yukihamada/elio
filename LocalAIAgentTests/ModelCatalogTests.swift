import XCTest
@testable import LocalAIAgent

/// Fixture tests for the model catalog in ModelSelectorView.swift.
/// All tests call the actual production functions (ModelCatalogFetcher.parse /
/// collect / perTokenPriceToPer1M / isOpenAIChatCompatible, ModelSelectorView
/// .mergedEntries / formatUSDPer1M / priceText). No network access.
final class ModelCatalogTests: XCTestCase {

    // MARK: - OpenAI-compatible (OpenAI / teai)

    func testParseOpenAIStyleList() throws {
        let json = """
        {"data": [
            {"id": "gpt-4o", "object": "model"},
            {"id": "gpt-4o-mini", "object": "model"},
            {"object": "model"}
        ]}
        """
        let page = try ModelCatalogFetcher.parse(provider: .openai, data: Data(json.utf8))
        XCTAssertEqual(page.entries.map(\.id), ["gpt-4o", "gpt-4o-mini"])
        XCTAssertTrue(page.entries.allSatisfy { $0.availability == .live })
        XCTAssertFalse(page.truncated)
        // OpenAI list has no pricing -> price must be unknown, never invented.
        XCTAssertTrue(page.entries.allSatisfy { !$0.hasVerifiedPrice })
    }

    func testParseOpenAIFiltersNonChatModels() throws {
        let json = """
        {"data": [
            {"id": "gpt-4o"},
            {"id": "gpt-4o-mini"},
            {"id": "o3"},
            {"id": "chatgpt-4o-latest"},
            {"id": "text-embedding-3-large"},
            {"id": "whisper-1"},
            {"id": "tts-1-hd"},
            {"id": "dall-e-3"},
            {"id": "gpt-image-1"},
            {"id": "omni-moderation-latest"},
            {"id": "gpt-4o-realtime-preview"},
            {"id": "gpt-4o-audio-preview"},
            {"id": "gpt-4o-search-preview"},
            {"id": "davinci-002"}
        ]}
        """
        let page = try ModelCatalogFetcher.parse(provider: .openai, data: Data(json.utf8))
        XCTAssertEqual(page.entries.map(\.id), ["gpt-4o", "gpt-4o-mini", "o3", "chatgpt-4o-latest"])
    }

    func testIsOpenAIChatCompatible() {
        // Keep
        for id in ["gpt-4o", "gpt-4o-mini", "gpt-4.1", "o1", "o3-mini", "o4-mini", "chatgpt-4o-latest"] {
            XCTAssertTrue(ModelCatalogFetcher.isOpenAIChatCompatible(id: id), "\(id) should be kept")
        }
        // Drop
        for id in ["text-embedding-3-small", "whisper-1", "gpt-4o-transcribe", "tts-1",
                   "dall-e-2", "gpt-image-1", "omni-moderation-2024-09-26",
                   "gpt-4o-realtime-preview", "gpt-4o-audio-preview", "gpt-4o-search-preview",
                   "codex-mini-latest", "davinci-002", "babbage-002"] {
            XCTAssertFalse(ModelCatalogFetcher.isOpenAIChatCompatible(id: id), "\(id) should be dropped")
        }
    }

    func testParseTeaiOpenAICompatible() throws {
        let json = #"{"data": [{"id": "teai/auto"}, {"id": "anthropic/claude-sonnet-5"}]}"#
        let page = try ModelCatalogFetcher.parse(provider: .teai, data: Data(json.utf8))
        XCTAssertEqual(page.entries.map(\.id), ["teai/auto", "anthropic/claude-sonnet-5"])
    }

    // MARK: - OpenRouter

    func testParseOpenRouterPricingConvertedToPer1M() throws {
        let json = """
        {"data": [
            {"id": "openai/gpt-4o", "name": "GPT-4o",
             "pricing": {"prompt": "0.0000025", "completion": "0.00001"}}
        ]}
        """
        let page = try ModelCatalogFetcher.parse(provider: .openrouter, data: Data(json.utf8))
        XCTAssertEqual(page.entries.count, 1)
        let e = page.entries[0]
        XCTAssertEqual(e.id, "openai/gpt-4o")
        XCTAssertEqual(e.name, "GPT-4o")
        XCTAssertEqual(e.inputCostPer1M ?? 0, 2.5, accuracy: 0.0001)
        XCTAssertEqual(e.outputCostPer1M ?? 0, 10.0, accuracy: 0.0001)
        XCTAssertTrue(e.hasVerifiedPrice)
    }

    func testPerTokenPriceRejectsCorruptValues() {
        // Negative
        XCTAssertNil(ModelCatalogFetcher.perTokenPriceToPer1M("-0.001"))
        XCTAssertNil(ModelCatalogFetcher.perTokenPriceToPer1M(-0.001))
        // Non-finite
        XCTAssertNil(ModelCatalogFetcher.perTokenPriceToPer1M("inf"))
        XCTAssertNil(ModelCatalogFetcher.perTokenPriceToPer1M(Double.infinity))
        XCTAssertNil(ModelCatalogFetcher.perTokenPriceToPer1M(Double.nan))
        // Absurd (> $100k per 1M => corrupt)
        XCTAssertNil(ModelCatalogFetcher.perTokenPriceToPer1M("1.0"))
        // Garbage
        XCTAssertNil(ModelCatalogFetcher.perTokenPriceToPer1M("abc"))
        XCTAssertNil(ModelCatalogFetcher.perTokenPriceToPer1M(nil))
        // Valid edge cases: free tier and normal pricing survive.
        XCTAssertEqual(ModelCatalogFetcher.perTokenPriceToPer1M("0") ?? -1, 0, accuracy: 1e-9)
        XCTAssertEqual(ModelCatalogFetcher.perTokenPriceToPer1M(0.0) ?? -1, 0, accuracy: 1e-9)
        XCTAssertEqual(ModelCatalogFetcher.perTokenPriceToPer1M("0.00000015") ?? -1, 0.15, accuracy: 1e-9)
    }

    // MARK: - Anthropic

    func testParseAnthropicList() throws {
        let json = """
        {"data": [
            {"id": "claude-sonnet-4-5", "display_name": "Claude Sonnet 4.5", "type": "model"},
            {"id": "claude-3-5-haiku-20241022", "display_name": "Claude 3.5 Haiku", "type": "model"}
        ], "has_more": false}
        """
        let page = try ModelCatalogFetcher.parse(provider: .anthropic, data: Data(json.utf8))
        XCTAssertEqual(page.entries.map(\.id), ["claude-sonnet-4-5", "claude-3-5-haiku-20241022"])
        XCTAssertEqual(page.entries[0].name, "Claude Sonnet 4.5")
        XCTAssertFalse(page.truncated)
    }

    func testParseAnthropicTruncationDisclosed() throws {
        let json = """
        {"data": [{"id": "claude-sonnet-4-5", "display_name": "Claude Sonnet 4.5"}],
         "has_more": true, "first_id": "a", "last_id": "b"}
        """
        let page = try ModelCatalogFetcher.parse(provider: .anthropic, data: Data(json.utf8))
        XCTAssertTrue(page.truncated, "has_more=true must surface as truncated")
    }

    // MARK: - Google

    func testParseGoogleListStripsPrefixAndFiltersGenerationMethods() throws {
        let json = """
        {"models": [
            {"name": "models/gemini-2.0-flash", "displayName": "Gemini 2.0 Flash",
             "supportedGenerationMethods": ["generateContent", "countTokens"]},
            {"name": "models/embedding-001", "displayName": "Embedding 001",
             "supportedGenerationMethods": ["embedContent"]},
            {"name": "models/aqa", "displayName": "AQA",
             "supportedGenerationMethods": ["generateAnswer"]},
            {"name": "models/gemini-1.5-pro", "displayName": "Gemini 1.5 Pro"}
        ]}
        """
        let page = try ModelCatalogFetcher.parse(provider: .google, data: Data(json.utf8))
        // embedding/aqa-only models are dropped; a model without the methods
        // field is also dropped (cannot confirm generateContent support).
        XCTAssertEqual(page.entries.map(\.id), ["gemini-2.0-flash"])
        XCTAssertEqual(page.entries[0].name, "Gemini 2.0 Flash")
        XCTAssertFalse(page.truncated)
    }

    func testParseGoogleTruncationDisclosed() throws {
        let json = """
        {"models": [
            {"name": "models/gemini-2.0-flash", "supportedGenerationMethods": ["generateContent"]}
        ], "nextPageToken": "abc123"}
        """
        let page = try ModelCatalogFetcher.parse(provider: .google, data: Data(json.utf8))
        XCTAssertTrue(page.truncated, "nextPageToken must surface as truncated")
    }

    // MARK: - Failure modes

    func testParseGarbageThrowsDecode() {
        XCTAssertThrowsError(
            try ModelCatalogFetcher.parse(provider: .openai, data: Data("not json".utf8))
        ) { error in
            XCTAssertEqual(error as? ModelCatalogError, .decode)
        }
    }

    func testParseWrongShapeThrowsDecode() {
        let json = #"{"unexpected": true}"#
        for provider in [CloudProvider.openai, .anthropic, .google, .openrouter, .teai] {
            XCTAssertThrowsError(
                try ModelCatalogFetcher.parse(provider: provider, data: Data(json.utf8)),
                "provider \(provider.rawValue) should throw .decode"
            ) { error in
                XCTAssertEqual(error as? ModelCatalogError, .decode)
            }
        }
    }

    // MARK: - Bundled fallback catalog

    func testBundledCatalogCoversAllProviders() {
        for provider in CloudProvider.allCases {
            let entries = BundledModelCatalog.entries(for: provider)
            XCTAssertFalse(entries.isEmpty, "\(provider.rawValue) needs bundled fallback ids")
            XCTAssertTrue(entries.allSatisfy { $0.availability == .bundled })
            // Bundled entries must never carry invented prices.
            XCTAssertTrue(entries.allSatisfy { !$0.hasVerifiedPrice })
            // Default model must always be selectable from the bundled list.
            XCTAssertTrue(entries.contains { $0.id == provider.defaultModel },
                          "\(provider.rawValue) defaultModel \(provider.defaultModel) missing from bundled list")
        }
    }

    // MARK: - Response size cap

    func testCollectEnforcesLimit() async {
        let stream = AsyncStream<UInt8> { continuation in
            for _ in 0..<100 { continuation.yield(UInt8(ascii: "a")) }
            continuation.finish()
        }
        do {
            let data = try await ModelCatalogFetcher.collect(stream, limit: 10)
            XCTFail("should have thrown, got \(data.count) bytes")
        } catch {
            XCTAssertEqual(error as? ModelCatalogError, .tooLarge)
        }
    }

    func testCollectUnderLimitSucceeds() async throws {
        let stream = AsyncStream<UInt8> { continuation in
            for b in "hello".utf8 { continuation.yield(b) }
            continuation.finish()
        }
        let data = try await ModelCatalogFetcher.collect(stream, limit: 10)
        XCTAssertEqual(String(data: data, encoding: .utf8), "hello")
    }

    func testMaxResponseBytesFitsLargeCatalogs() {
        // 8 MB bound: OpenRouter's full catalog (300+ models with pricing)
        // exceeds the old 1 MB cap; the bound must still exist.
        XCTAssertEqual(ModelCatalogFetcher.maxResponseBytes, 8_000_000)
    }

    // MARK: - Merging: live state, selection preservation, dedup

    func testMergeLiveEmptyDoesNotRepopulateBundled() {
        let merged = ModelSelectorView.mergedEntries(
            live: [], provider: .openai, custom: [], selectedID: ""
        )
        XCTAssertTrue(merged.isEmpty,
                      "a live empty result must not fall back to bundled entries")
    }

    func testMergeNilLiveUsesBundled() {
        let merged = ModelSelectorView.mergedEntries(
            live: nil, provider: .openai, custom: [], selectedID: ""
        )
        XCTAssertEqual(merged.map(\.id), BundledModelCatalog.entries(for: .openai).map(\.id))
        XCTAssertTrue(merged.allSatisfy { $0.availability == .bundled })
    }

    func testMergePreservesSelectedIDAbsentFromResults() {
        let live = [ModelCatalogEntry(id: "gpt-4o", availability: .live)]
        let merged = ModelSelectorView.mergedEntries(
            live: live, provider: .openai, custom: [], selectedID: "gpt-4-legacy"
        )
        XCTAssertTrue(merged.contains { $0.id == "gpt-4-legacy" && $0.availability == .custom },
                      "selected id absent from live results must stay visible as custom")
        XCTAssertEqual(merged.filter { $0.id == "gpt-4-legacy" }.count, 1)
    }

    func testMergeDeduplicatesByID() {
        let live = [ModelCatalogEntry(id: "a", availability: .live)]
        let custom = [
            ModelCatalogEntry(id: "a", availability: .custom),   // dup of live
            ModelCatalogEntry(id: "b", availability: .custom),
            ModelCatalogEntry(id: "b", availability: .custom)    // dup of custom
        ]
        let merged = ModelSelectorView.mergedEntries(
            live: live, provider: .openai, custom: custom, selectedID: "a"
        )
        XCTAssertEqual(merged.map(\.id), ["a", "b"])
        // Live entry wins over the custom duplicate.
        XCTAssertEqual(merged.first { $0.id == "a" }?.availability, .live)
    }

    // MARK: - Price formatting (locale-aware)

    func testFormatUSDPer1MUsesLocaleCurrency() {
        let enUS = Locale(identifier: "en_US")
        let s = ModelSelectorView.formatUSDPer1M(2.5, locale: enUS)
        XCTAssertNotNil(s)
        XCTAssertTrue(s!.contains("2.50") || s!.contains("2.5"), "got \(s!)")
        XCTAssertTrue(s!.contains("$") || s!.contains("US$"), "en_US should show $: \(s!)")
    }

    func testFormatUSDPer1MRejectsInvalid() {
        XCTAssertNil(ModelSelectorView.formatUSDPer1M(-1))
        XCTAssertNil(ModelSelectorView.formatUSDPer1M(.infinity))
        XCTAssertNil(ModelSelectorView.formatUSDPer1M(.nan))
    }

    func testPriceTextUsesLocalizedTemplates() throws {
        let entry = ModelCatalogEntry(id: "x", inputCostPer1M: 2.5, outputCostPer1M: 10)
        for (language, expected) in [
            ("en", "in $2.50/1M tokens • out $10.00/1M tokens"),
            ("ja", "入力 $2.50/100万トークン • 出力 $10.00/100万トークン")
        ] {
            let path = try XCTUnwrap(Bundle.main.path(forResource: language, ofType: "lproj"))
            let bundle = try XCTUnwrap(Bundle(path: path))
            let text = ModelSelectorView.priceText(entry, locale: Locale(identifier: "en_US"), bundle: bundle)
            XCTAssertEqual(text, expected, "\(language) template")
        }

        // No price -> nil (caller shows "price unknown").
        let free = ModelCatalogEntry(id: "y")
        XCTAssertNil(ModelSelectorView.priceText(free))
    }
}
