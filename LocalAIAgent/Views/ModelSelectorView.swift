import SwiftUI

// MARK: - Model Catalog (helper, same file to avoid pbx registration)

/// One model entry shown in the selector.
/// `id` is the exact string persisted via the `selectedModel` binding and sent
/// to the provider API — do not transform it.
struct ModelCatalogEntry: Identifiable, Equatable {
    enum Availability: Equatable {
        /// Shipped in the app as a known-good default for this provider.
        case bundled
        /// Returned by the provider's live model list API.
        case live
        /// User-entered custom ID (not verified against any list).
        case custom
    }

    let id: String
    var displayName: String? = nil
    var inputCostPer1M: Double? = nil   // USD per 1M input tokens; nil = unknown
    var outputCostPer1M: Double? = nil  // USD per 1M output tokens; nil = unknown
    var availability: Availability = .bundled

    var name: String { displayName ?? id }

    /// Price is only shown when the provider's live API reported it.
    /// Bundled entries keep nil so we never present stale hard-coded numbers.
    var hasVerifiedPrice: Bool { inputCostPer1M != nil || outputCostPer1M != nil }
}

/// Outcome of parsing one provider list page.
struct ModelCatalogPage: Equatable {
    var entries: [ModelCatalogEntry]
    /// True when the provider reports more pages than we fetched.
    /// We deliberately fetch a single large page (no pagination loop, no
    /// retries) and disclose truncation instead of chasing every page.
    var truncated: Bool
}

/// Result of a refresh attempt. Errors carry no secrets and no response bodies.
enum ModelCatalogError: Error, Equatable {
    case noAPIKey
    case unsupportedProvider
    case httpStatus(Int)
    case rateLimited
    case timeout
    case network
    case decode
    case tooLarge
}

/// Fetches the current model list from each provider's public list endpoint.
///
/// Security rules (see tasks/lessons.md MCP section):
/// - https only, ephemeral session, redirects refused so the API key in the
///   Authorization header can never be forwarded to another host.
/// - The key is read from Keychain at call time, used only for this request,
///   and is never logged or included in errors.
/// - Response body is capped (1 MB) and the whole request has a bounded
///   timeout (15 s). No automatic retries; 429 surfaces as `.rateLimited`.
/// - This performs a *list* call only — it never triggers paid inference.
enum ModelCatalogFetcher {

    private static let timeout: TimeInterval = 15
    /// OpenRouter's catalog (300+ models with pricing blobs) can exceed 1 MB;
    /// 8 MB still bounds memory while fitting all current provider catalogs.
    static let maxResponseBytes = 8_000_000  // 8 MB

    /// Refuses redirects so credentials cannot leak to a different host on 3xx.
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

    private static func makeSession() -> (URLSession, AnyObject) {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = timeout
        cfg.timeoutIntervalForResource = timeout
        cfg.httpAdditionalHeaders = nil
        let delegate = NoRedirectDelegate()
        return (URLSession(configuration: cfg, delegate: delegate, delegateQueue: nil), delegate)
    }

    /// Fetch one (large) page of the live model list for `provider` using `apiKey`.
    /// Never call during development with a real key; wire to explicit UI action only.
    ///
    /// Single attempt, no pagination loop, no retries: Anthropic `limit=1000`
    /// and Google `pageSize=1000` cover today's catalogs in one request; if the
    /// provider still reports a next page, `truncated` is set and disclosed.
    static func fetch(provider: CloudProvider, apiKey: String) async throws -> ModelCatalogPage {
        var request: URLRequest

        switch provider {
        case .openai:
            request = URLRequest(url: URL(string: "https://api.openai.com/v1/models")!)
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        case .anthropic:
            // limit max is 1000; has_more in the response flags truncation.
            request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/models?limit=1000")!)
            request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        case .google:
            // Key goes in the header, never in the URL (URLs end up in logs).
            // pageSize max is 1000; nextPageToken in the response flags truncation.
            request = URLRequest(url: URL(string: "https://generativelanguage.googleapis.com/v1beta/models?pageSize=1000")!)
            request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        case .openrouter:
            request = URLRequest(url: URL(string: "https://openrouter.ai/api/v1/models")!)
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        case .teai:
            // teai.io is OpenAI-compatible.
            request = URLRequest(url: URL(string: "https://api.teai.io/v1/models")!)
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        request.httpMethod = "GET"
        request.timeoutInterval = timeout

        let (session, delegate) = makeSession()
        _ = delegate  // keep delegate alive for the session's lifetime
        defer { session.invalidateAndCancel() }

        let bytes: URLSession.AsyncBytes
        let response: URLResponse
        do {
            (bytes, response) = try await session.bytes(for: request)
        } catch let error as URLError where error.code == .timedOut {
            throw ModelCatalogError.timeout
        } catch {
            throw ModelCatalogError.network
        }

        guard let http = response as? HTTPURLResponse else {
            throw ModelCatalogError.network
        }
        if http.statusCode == 429 {
            // Surface as-is; caller must not auto-retry.
            throw ModelCatalogError.rateLimited
        }
        guard (200..<300).contains(http.statusCode) else {
            throw ModelCatalogError.httpStatus(http.statusCode)
        }

        let data = try await collect(bytes, limit: maxResponseBytes)
        return try parse(provider: provider, data: data)
    }

    /// Accumulate a byte stream up to `limit`, throwing `.tooLarge` if exceeded.
    static func collect<S: AsyncSequence>(_ stream: S, limit: Int) async throws -> Data
    where S.Element == UInt8 {
        var data = Data()
        data.reserveCapacity(min(limit, 64 * 1024))
        for try await byte in stream {
            data.append(byte)
            if data.count > limit { throw ModelCatalogError.tooLarge }
        }
        return data
    }

    /// Parse the provider's list response. Unknown shapes throw `.decode`;
    /// individual entries with missing ids are skipped, never fatal.
    static func parse(provider: CloudProvider, data: Data) throws -> ModelCatalogPage {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ModelCatalogError.decode
        }

        switch provider {
        case .openai, .teai:
            // OpenAI-compatible: {"data": [{"id": ...}, ...]}
            guard let list = root["data"] as? [[String: Any]] else {
                throw ModelCatalogError.decode
            }
            let entries = list.compactMap { item -> ModelCatalogEntry? in
                guard let id = item["id"] as? String, !id.isEmpty else { return nil }
                return ModelCatalogEntry(
                    id: id,
                    displayName: (item["name"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                    availability: .live
                )
            }
            // The list endpoint also returns embeddings / audio / image / and
            // responses-only models that the chat-completions path cannot use.
            // Listing a model proves availability only — nothing about inference
            // is inferred beyond the id-based compatibility filter.
            let filtered = entries.filter { isOpenAIChatCompatible(id: $0.id) }
            return ModelCatalogPage(entries: filtered, truncated: false)

        case .openrouter:
            // OpenAI-compatible plus "pricing": {"prompt", "completion"} (USD per token).
            guard let list = root["data"] as? [[String: Any]] else {
                throw ModelCatalogError.decode
            }
            let entries = list.compactMap { item -> ModelCatalogEntry? in
                guard let id = item["id"] as? String, !id.isEmpty else { return nil }
                var entry = ModelCatalogEntry(
                    id: id,
                    displayName: (item["name"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                    availability: .live
                )
                if let pricing = item["pricing"] as? [String: Any] {
                    entry.inputCostPer1M = perTokenPriceToPer1M(pricing["prompt"])
                    entry.outputCostPer1M = perTokenPriceToPer1M(pricing["completion"])
                }
                return entry
            }
            return ModelCatalogPage(entries: entries, truncated: false)

        case .anthropic:
            // {"data": [{"id", "display_name"}], "has_more": bool}
            guard let list = root["data"] as? [[String: Any]] else {
                throw ModelCatalogError.decode
            }
            let entries = list.compactMap { item -> ModelCatalogEntry? in
                guard let id = item["id"] as? String, !id.isEmpty else { return nil }
                return ModelCatalogEntry(
                    id: id,
                    displayName: (item["display_name"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                    availability: .live
                )
            }
            let truncated = (root["has_more"] as? Bool) ?? false
            return ModelCatalogPage(entries: entries, truncated: truncated)

        case .google:
            // {"models": [{"name": "models/x", "displayName", "supportedGenerationMethods"}],
            //  "nextPageToken": "..."?}
            guard let list = root["models"] as? [[String: Any]] else {
                throw ModelCatalogError.decode
            }
            let entries = list.compactMap { item -> ModelCatalogEntry? in
                // Only models that can actually generate content via
                // generateContent (the chat path) — excludes embedding /
                // ranking / aqa-only models.
                let methods = item["supportedGenerationMethods"] as? [String] ?? []
                guard methods.contains("generateContent") else { return nil }
                guard let rawName = item["name"] as? String, !rawName.isEmpty else { return nil }
                let id = rawName.hasPrefix("models/") ? String(rawName.dropFirst("models/".count)) : rawName
                guard !id.isEmpty else { return nil }
                return ModelCatalogEntry(
                    id: id,
                    displayName: (item["displayName"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                    availability: .live
                )
            }
            let nextToken = root["nextPageToken"] as? String
            return ModelCatalogPage(entries: entries, truncated: !(nextToken?.isEmpty ?? true))
        }
    }

    /// Conservative id-based filter for the OpenAI chat-completions path.
    /// Keeps gpt-*/o*/chatgpt-* families, drops embeddings/audio/image/moderation/
    /// and other non-chat ids. Unknown-but-plausible ids are kept (listing does
    /// not confirm inference; the provider validates at send time).
    static func isOpenAIChatCompatible(id: String) -> Bool {
        let lower = id.lowercased()
        let nonChatMarkers = [
            "embed",            // text-embedding-*
            "whisper",          // audio transcription
            "tts",              // text-to-speech
            "dall-e",           // image
            "dalle",
            "image",            // gpt-image-*
            "moderation",
            "transcribe",
            "realtime",         // realtime-only models
            "audio",            // audio-only variants
            "search",           // search-only
            "codex",            // codex (responses-only legacy)
            "davinci", "babbage", "curie", "ada"  // legacy completion-only
        ]
        for marker in nonChatMarkers where lower.contains(marker) {
            return false
        }
        return true
    }

    /// OpenRouter pricing strings are USD per token; convert to USD per 1M tokens.
    /// Rejects negative, non-finite and absurd values (> $100k/1M) as corrupt.
    static func perTokenPriceToPer1M(_ value: Any?) -> Double? {
        let raw: Double?
        if let s = value as? String {
            raw = Double(s)
        } else if let d = value as? Double {
            raw = d
        } else if let n = value as? NSNumber {
            raw = n.doubleValue
        } else {
            raw = nil
        }
        guard let perToken = raw, perToken.isFinite, perToken >= 0 else { return nil }
        let per1M = perToken * 1_000_000
        guard per1M.isFinite, per1M <= 100_000 else { return nil }
        return per1M
    }
}

/// Bundled fallback entries: ids only, no invented prices or capability claims.
/// These exist so the selector works offline / without an API key; the UI marks
/// them as unverified and offers refresh + custom entry.
enum BundledModelCatalog {
    static func entries(for provider: CloudProvider) -> [ModelCatalogEntry] {
        let ids: [String]
        switch provider {
        case .openai:
            ids = ["gpt-4o", "gpt-4o-mini"]
        case .anthropic:
            ids = ["claude-sonnet-4-5", "claude-3-5-sonnet-20241022", "claude-3-5-haiku-20241022"]
        case .google:
            ids = ["gemini-2.0-flash-exp", "gemini-1.5-pro", "gemini-1.5-flash"]
        case .openrouter:
            ids = ["anthropic/claude-3.5-sonnet", "openai/gpt-4o", "meta-llama/llama-3.3-70b-instruct", "google/gemini-2.0-flash-001"]
        case .teai:
            ids = ["teai/auto"]
        }
        return ids.map { ModelCatalogEntry(id: $0, availability: .bundled) }
    }
}

// MARK: - Model selector view

/// Model selector for each cloud provider.
///
/// Shows bundled fallback entries plus, on explicit user request, the live model
/// list fetched with the provider API key stored in Keychain. Also supports a
/// custom model id. The selected value is written back verbatim through
/// `selectedModel` (persisted by the caller under `selected_model_<provider>`).
struct ModelSelectorView: View {
    let provider: CloudProvider
    @Binding var selectedModel: String
    @Environment(\.dismiss) private var dismiss

    @State private var searchText = ""
    /// Live entries from the last successful refresh. nil = never refreshed
    /// (bundled fallback shown); non-nil (even empty) = live state, so a live
    /// empty result never silently repopulates the unverified bundled list.
    @State private var liveEntries: [ModelCatalogEntry]? = nil
    @State private var liveTruncated = false
    @State private var customEntries: [ModelCatalogEntry] = []
    @State private var isRefreshing = false
    @State private var lastRefreshError: ModelCatalogError?
    @State private var customIDInput = ""

    private var customIDsKey: String { "model_hub_custom_ids_\(provider.rawValue)" }

    var body: some View {
        NavigationView {
            ZStack {
                Color.chatBackgroundDynamic
                    .ignoresSafeArea()

                List {
                    statusSection
                    modelSection
                    customSection
                }
                .listStyle(.insetGrouped)
            }
            .navigationTitle(provider.displayName)
            .navigationBarTitleDisplayMode(.inline)
            .searchable(
                text: $searchText,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: Text(String(localized: "model_hub.search.prompt"))
            )
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "common.close")) { dismiss() }
                }
            }
        }
        .onAppear {
            loadCustomIDs()
        }
    }

    // MARK: Sections

    @ViewBuilder
    private var statusSection: some View {
        Section {
            if liveEntries != nil {
                Label(
                    String(localized: "model_hub.status.live"),
                    systemImage: "checkmark.circle.fill"
                )
                .foregroundStyle(.green)

                if liveTruncated {
                    Label(
                        String(localized: "model_hub.status.truncated"),
                        systemImage: "exclamationmark.triangle"
                    )
                    .font(.caption)
                    .foregroundStyle(.orange)
                }
            } else {
                Label(
                    String(localized: "model_hub.status.unverified"),
                    systemImage: "exclamationmark.circle"
                )
                .foregroundStyle(.secondary)
            }

            if let error = lastRefreshError {
                Text(errorMessage(for: error))
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            Button(action: refresh) {
                HStack {
                    if isRefreshing {
                        ProgressView()
                            .scaleEffect(0.8)
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                    Text(String(localized: "model_hub.refresh"))
                }
            }
            .disabled(isRefreshing)
        } footer: {
            Text(String(localized: "model_hub.refresh.footer"))
        }
    }

    @ViewBuilder
    private var modelSection: some View {
        Section {
            ForEach(filteredEntries) { entry in
                modelRow(entry)
            }
        } header: {
            Text(String(localized: "model_hub.section.models"))
        }
    }

    @ViewBuilder
    private var customSection: some View {
        Section {
            HStack {
                TextField(
                    String(localized: "model_hub.custom.placeholder"),
                    text: $customIDInput
                )
                .textFieldStyle(.plain)
                .font(.system(.body, design: .monospaced))
                .autocapitalization(.none)
                .autocorrectionDisabled()

                Button(String(localized: "common.add")) {
                    addCustomID()
                }
                .disabled(customIDInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        } header: {
            Text(String(localized: "model_hub.custom.section"))
        } footer: {
            Text(String(localized: "model_hub.custom.footer"))
        }
    }

    // MARK: Rows

    @ViewBuilder
    private func modelRow(_ entry: ModelCatalogEntry) -> some View {
        Button(action: {
            selectedModel = entry.id
            dismiss()
        }) {
            HStack(spacing: 12) {
                Image(systemName: "cpu.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(.blue)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Color.blue.opacity(0.15)))

                VStack(alignment: .leading, spacing: 4) {
                    Text(entry.name)
                        .font(.headline)
                        .foregroundStyle(.primary)

                    Text(entry.id)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    HStack(spacing: 6) {
                        availabilityBadge(entry.availability)

                        if let price = Self.priceText(entry) {
                            Text(price)
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        } else {
                            Text(String(localized: "model_hub.price.unknown"))
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    }
                }

                Spacer()

                if selectedModel == entry.id {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.blue)
                }
            }
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func availabilityBadge(_ availability: ModelCatalogEntry.Availability) -> some View {
        let (key, color): (String, Color) = {
            switch availability {
            case .live: return ("model_hub.badge.live", .green)
            case .bundled: return ("model_hub.badge.bundled", .orange)
            case .custom: return ("model_hub.badge.custom", .purple)
            }
        }()
        Text(String(localized: String.LocalizationValue(key)))
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(color.opacity(0.12)))
    }

    // MARK: Data

    /// Merged, de-duplicated list actually shown. Pure and static so it can be
    /// unit-tested without instantiating the view.
    /// - Base is the live page when a refresh succeeded (even if empty — a live
    ///   empty result must NOT silently repopulate the unverified bundled list),
    ///   otherwise the bundled fallback.
    /// - The currently selected id is always preserved as a `.custom` row when
    ///   absent from the base list, so a stale/removed selection stays visible
    ///   and selectable instead of vanishing.
    static func mergedEntries(
        live: [ModelCatalogEntry]?,
        provider: CloudProvider,
        custom: [ModelCatalogEntry],
        selectedID: String
    ) -> [ModelCatalogEntry] {
        let base: [ModelCatalogEntry]
        if let live = live {
            base = live
        } else {
            base = BundledModelCatalog.entries(for: provider)
        }
        var seen = Set<String>()
        var result: [ModelCatalogEntry] = []
        for entry in base + custom {
            if seen.insert(entry.id).inserted {
                result.append(entry)
            }
        }
        if !selectedID.isEmpty && !seen.contains(selectedID) {
            result.append(ModelCatalogEntry(id: selectedID, availability: .custom))
        }
        return result
    }

    private var filteredEntries: [ModelCatalogEntry] {
        let merged = Self.mergedEntries(
            live: liveEntries,
            provider: provider,
            custom: customEntries,
            selectedID: selectedModel
        )
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return merged }
        return merged.filter {
            $0.id.lowercased().contains(q) || $0.name.lowercased().contains(q)
        }
    }

    private func refresh() {
        // Explicit user action only — never call automatically.
        guard !isRefreshing else { return }
        guard let apiKey = KeychainManager.shared.getAPIKey(for: provider.apiKeyProvider),
              !apiKey.isEmpty else {
            lastRefreshError = .noAPIKey
            return
        }
        isRefreshing = true
        lastRefreshError = nil
        let currentProvider = provider
        Task { @MainActor in
            defer { isRefreshing = false }
            do {
                let page = try await ModelCatalogFetcher.fetch(provider: currentProvider, apiKey: apiKey)
                // Single attempt only; no retry on any failure (incl. 429).
                liveEntries = page.entries
                liveTruncated = page.truncated
            } catch let error as ModelCatalogError {
                lastRefreshError = error
            } catch {
                lastRefreshError = .network
            }
        }
    }

    private func addCustomID() {
        let id = customIDInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else { return }
        if !customEntries.contains(where: { $0.id == id }) {
            customEntries.append(ModelCatalogEntry(id: id, availability: .custom))
            persistCustomIDs()
        }
        customIDInput = ""
        // Selecting the just-added id is the most likely intent.
        selectedModel = id
        dismiss()
    }

    private func loadCustomIDs() {
        let ids = UserDefaults.standard.stringArray(forKey: customIDsKey) ?? []
        customEntries = ids.map { ModelCatalogEntry(id: $0, availability: .custom) }
    }

    private func persistCustomIDs() {
        UserDefaults.standard.set(customEntries.map(\.id), forKey: customIDsKey)
    }

    // MARK: Formatting

    /// Format a USD-per-1M-token price in the user's locale (currency symbol,
    /// decimal separator and grouping all follow the current locale).
    /// Static so it is unit-testable without the view.
    static func formatUSDPer1M(_ value: Double, locale: Locale = .current) -> String? {
        guard value.isFinite, value >= 0 else { return nil }
        let fmt = NumberFormatter()
        fmt.numberStyle = .currency
        fmt.currencyCode = "USD"
        fmt.locale = locale
        if value == 0 {
            fmt.maximumFractionDigits = 0
        } else if value < 0.01 {
            fmt.maximumFractionDigits = 4
        } else if value < 1 {
            fmt.maximumFractionDigits = 3
        } else {
            fmt.maximumFractionDigits = 2
        }
        return fmt.string(from: NSNumber(value: value))
    }

    /// "in $2.50/1M • out $10.00/1M" via localized templates (word order and
    /// currency presentation follow the locale, never hardcoded).
    static func priceText(_ entry: ModelCatalogEntry, locale: Locale = .current, bundle: Bundle = .main) -> String? {
        var parts: [String] = []
        if let input = entry.inputCostPer1M, let s = formatUSDPer1M(input, locale: locale) {
            parts.append(String(format: bundle.localizedString(forKey: "model_hub.price.input", value: nil, table: nil), s))
        }
        if let output = entry.outputCostPer1M, let s = formatUSDPer1M(output, locale: locale) {
            parts.append(String(format: bundle.localizedString(forKey: "model_hub.price.output", value: nil, table: nil), s))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " • ")
    }

    private func errorMessage(for error: ModelCatalogError) -> String {
        switch error {
        case .noAPIKey:
            return String(localized: "model_hub.error.no_key")
        case .unsupportedProvider:
            return String(localized: "model_hub.error.unsupported")
        case .httpStatus(let code):
            return String(format: String(localized: "model_hub.error.http"), code)
        case .rateLimited:
            return String(localized: "model_hub.error.rate_limited")
        case .timeout:
            return String(localized: "model_hub.error.timeout")
        case .network:
            return String(localized: "model_hub.error.network")
        case .decode:
            return String(localized: "model_hub.error.decode")
        case .tooLarge:
            return String(localized: "model_hub.error.too_large")
        }
    }
}

#Preview {
    @Previewable @State var selectedModel = "gpt-4o"
    ModelSelectorView(provider: .openai, selectedModel: $selectedModel)
}
