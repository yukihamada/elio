import SwiftUI

/// Quick model/mode switcher shown from the header pill.
/// Lists backend modes (local, chatweb.ai, P2P), external cloud providers and
/// downloaded local models. All switches go through the existing
/// ChatModeManager.setMode / setCloudProvider paths.
/// Consent is scoped: chatweb mode uses the shared `cloudAIConsentGiven` via
/// CloudAIConsentView, while each external provider requires its own consent
/// (CloudAIConsent.Scope.external) shown with provider-specific disclosure —
/// the shared chatweb consent never authorizes external providers.
struct ModelSwitcherView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var chatModeManager = ChatModeManager.shared
    @ObservedObject private var modelLoader = ModelLoader.shared
    @ObservedObject private var networkMonitor = NetworkMonitor.shared

    @AppStorage("cloudAIConsentGiven") private var cloudAIConsentGiven: Bool = false
    // Written ONLY for the chatweb path after the user accepts the consent
    // sheet (mirrors the Settings/ChatView contract). The external provider
    // path must never write this flag.
    @AppStorage("chatwebModeEnabled") private var chatwebModeEnabled: Bool = false

    @State private var isLoadingModel = false
    @State private var loadingModelId: String?
    @State private var showCloudAIConsent = false
    /// The consent scope awaiting acceptance: nil = chatweb.ai, otherwise an
    /// external provider that must get its own per-provider consent.
    @State private var pendingCloudProvider: CloudProvider?
    @State private var showingModelSelectorFor: CloudProvider?
    /// Visible, non-silent error surface for setMode failures.
    @State private var switchErrorMessage: String?
    /// True when the error is about a missing API key — offers a Settings action.
    @State private var switchErrorNeedsAPIKey = false

    private var downloadedModels: [(id: String, info: ModelLoader.ModelInfo?)] {
        let ids = modelLoader.getDownloadedModels()
        return ids.map { id in
            (id: id, info: modelLoader.getModelInfo(id))
        }.sorted { lhs, rhs in
            (lhs.info?.name ?? lhs.id) < (rhs.info?.name ?? rhs.id)
        }
    }

    /// Modes surfaced in the switcher. External API providers have their own section.
    private var switchableModes: [ChatMode] {
        [.local, .chatweb, .privateP2P, .publicP2P, .p2pMesh]
    }

    /// True while the local model is generating — switching mid-generation is blocked.
    private var isSwitchDisabled: Bool {
        isLoadingModel || chatModeManager.isGenerating
    }

    var body: some View {
        NavigationView {
            ZStack {
                Color.chatBackgroundDynamic
                    .ignoresSafeArea()

                List {
                    // Visible error surface for failed mode switches
                    if let switchErrorMessage {
                        Section {
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(.orange)
                                Text(switchErrorMessage)
                                    .font(.footnote)
                                    .foregroundStyle(.primary)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer()
                                Button {
                                    self.switchErrorMessage = nil
                                    self.switchErrorNeedsAPIKey = false
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(.secondary)
                                }
                                .accessibilityLabel(String(localized: "common.close"))
                            }
                            if switchErrorNeedsAPIKey {
                                Button {
                                    self.switchErrorMessage = nil
                                    switchErrorNeedsAPIKey = false
                                    dismiss()
                                    // Ask the app to open Settings (handled by ChatView's observer).
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                                        NotificationCenter.default.post(name: .showSettingsRequest, object: nil)
                                    }
                                } label: {
                                    Label(
                                        String(localized: "chat_workspace.switcher.error.open_settings", defaultValue: "設定を開く"),
                                        systemImage: "gear"
                                    )
                                    .font(.footnote)
                                }
                            }
                        }
                    }

                    // Mode section
                    Section {
                        ForEach(switchableModes) { mode in
                            modeRow(mode)
                        }
                    } header: {
                        Text(String(localized: "chat_workspace.switcher.section.mode", defaultValue: "モード"))
                    }

                    // External cloud providers (genius mode)
                    Section {
                        ForEach(CloudProvider.allCases) { provider in
                            cloudProviderRow(provider)
                        }
                    } header: {
                        Text(String(localized: "chat_workspace.switcher.section.cloud", defaultValue: "クラウドプロバイダ"))
                    } footer: {
                        Text(String(localized: "chat_workspace.switcher.cloud.footer", defaultValue: "外部APIを使うにはAPIキーとクラウド利用への同意が必要です。同意前に通信は行われません。"))
                    }

                    // Local models section
                    Section {
                        if downloadedModels.isEmpty {
                            HStack(spacing: 8) {
                                Image(systemName: "arrow.down.to.line")
                                    .foregroundStyle(.secondary)
                                Text(String(localized: "chat_workspace.switcher.no_models", defaultValue: "ダウンロード済みモデルなし"))
                                    .foregroundStyle(.secondary)
                                    .font(.subheadline)
                            }
                        } else {
                            ForEach(downloadedModels, id: \.id) { model in
                                localModelRow(model.id, info: model.info)
                            }
                        }
                    } header: {
                        Text(String(localized: "chat_workspace.switcher.section.models", defaultValue: "ローカルモデル"))
                    } footer: {
                        if !downloadedModels.isEmpty {
                            Text(String(localized: "chat_workspace.switcher.models.footer", defaultValue: "設定からモデルの追加・削除ができます"))
                        }
                    }
                }
                .listStyle(.insetGrouped)
            }
            .navigationTitle(String(localized: "chat_workspace.switcher.title", defaultValue: "モデル切り替え"))
            #if !targetEnvironment(macCatalyst)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(String(localized: "common.close")) { dismiss() }
                }
            }
        }
        // Consent sheet. chatweb uses the legacy shared consent; external
        // providers get a provider-specific sheet and their own storage key —
        // accepting one scope never grants the other.
        .sheet(isPresented: $showCloudAIConsent) {
            CloudAIConsentView(
                onAgree: {
                    if let provider = pendingCloudProvider {
                        // External provider: record ONLY the provider-scoped
                        // consent. Never write chatwebModeEnabled from here.
                        CloudAIConsent.grantConsent(for: .external(provider))
                        pendingCloudProvider = nil
                        showCloudAIConsent = false
                        activateCloudProvider(provider)
                    } else {
                        // chatweb path — preserves the ChatView/Settings contract.
                        cloudAIConsentGiven = true
                        chatwebModeEnabled = true
                        showCloudAIConsent = false
                        chatModeManager.setMode(.chatweb)
                        if chatModeManager.currentMode == .chatweb {
                            dismiss()
                        } else {
                            switchErrorMessage = chatModeManager.error?.localizedDescription
                        }
                    }
                },
                onCancel: {
                    pendingCloudProvider = nil
                    showCloudAIConsent = false
                },
                scope: pendingCloudProvider.map { .external($0) } ?? .chatweb
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.hidden)
        }
        // Explicit model selection for a configured provider, via the existing
        // ModelSelectorView. Selection is persisted under selected_model_<provider>
        // exactly like Settings does; no automatic requests are made.
        .sheet(item: $showingModelSelectorFor) { provider in
            ModelSelectorView(
                provider: provider,
                selectedModel: Binding(
                    get: {
                        UserDefaults.standard.string(forKey: "selected_model_\(provider.rawValue)")
                            ?? provider.defaultModel
                    },
                    set: { newValue in
                        UserDefaults.standard.set(newValue, forKey: "selected_model_\(provider.rawValue)")
                    }
                )
            )
        }
    }

    // MARK: - Rows

    private func modeRow(_ mode: ChatMode) -> some View {
        let isAvailable = chatModeManager.isModeAvailable(mode)
        let isSelected = chatModeManager.currentMode == mode
        return Button(action: { selectMode(mode) }) {
            HStack(spacing: 12) {
                Image(systemName: mode.icon)
                    .font(.system(size: 18))
                    .foregroundStyle(isAvailable ? mode.color : Color.secondary)
                    .frame(width: 32)

                VStack(alignment: .leading, spacing: 2) {
                    Text(mode.displayName)
                        .font(.headline)
                        .foregroundStyle(isAvailable ? .primary : .secondary)
                    Text(mode.description)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(mode.color)
                } else if !isAvailable {
                    Text(String(localized: "chat_workspace.switcher.unavailable", defaultValue: "利用不可"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .disabled(isSwitchDisabled || !isAvailable)
        .accessibilityHint(
            isAvailable
                ? String(localized: "chat_workspace.switcher.mode.hint", defaultValue: "このモードに切り替えます")
                : String(localized: "chat_workspace.switcher.unavailable.hint", defaultValue: "このモードは現在利用できません")
        )
    }

    private func cloudProviderRow(_ provider: CloudProvider) -> some View {
        let isConfigured = KeychainManager.shared.hasAPIKey(for: provider.apiKeyProvider)
        let isSelected = chatModeManager.currentMode == .genius
            && chatModeManager.selectedCloudProvider == provider
        let selectedModelId = UserDefaults.standard.string(forKey: "selected_model_\(provider.rawValue)")
            ?? provider.defaultModel
        return Button(action: { selectCloudProvider(provider) }) {
            HStack(spacing: 12) {
                Image(systemName: provider.icon)
                    .font(.system(size: 18))
                    .foregroundStyle(isConfigured ? Color.purple : Color.secondary)
                    .frame(width: 32)

                VStack(alignment: .leading, spacing: 2) {
                    Text(provider.displayName)
                        .font(.headline)
                        .foregroundStyle(isConfigured ? .primary : .secondary)
                    if isConfigured {
                        Text(selectedModelId)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    } else {
                        Text(String(localized: "chat_workspace.switcher.provider.needs_key", defaultValue: "APIキー未設定 — 設定で追加"))
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }

                Spacer()

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.purple)
                } else if isConfigured {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .disabled(isSwitchDisabled)
        .accessibilityHint(
            isConfigured
                ? String(localized: "chat_workspace.switcher.provider.hint", defaultValue: "このプロバイダに切り替えるか、モデルを選択します")
                : String(localized: "chat_workspace.switcher.provider.needs_key.hint", defaultValue: "APIキーは設定画面で追加できます")
        )
    }

    private func localModelRow(_ modelId: String, info: ModelLoader.ModelInfo?) -> some View {
        Button(action: { selectLocalModel(modelId) }) {
            HStack(spacing: 12) {
                Image(systemName: info?.supportsVision == true ? "eye.fill" : "cpu.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(.green)
                    .frame(width: 32)

                VStack(alignment: .leading, spacing: 2) {
                    Text(info?.name ?? modelId)
                        .font(.headline)
                        .foregroundStyle(.primary)

                    HStack(spacing: 6) {
                        if let info = info {
                            Text(info.size)
                            if info.supportsVision {
                                Text("•")
                                Text("Vision")
                                    .foregroundStyle(.purple)
                            }
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Spacer()

                if isLoadingModel && loadingModelId == modelId {
                    ProgressView()
                } else if appState.currentModelId == modelId && appState.isModelLoaded && chatModeManager.currentMode == .local {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
            }
        }
        .disabled(isSwitchDisabled)
    }

    // MARK: - Selection

    private func selectMode(_ mode: ChatMode) {
        switchErrorMessage = nil
        switchErrorNeedsAPIKey = false

        // Cloud mode requires chatweb-scoped consent first — show the consent
        // sheet and do NOT touch chatwebModeEnabled until the user accepts.
        if mode == .chatweb && CloudAIConsent.requiresConsentPrompt(for: .chatweb) {
            pendingCloudProvider = nil
            showCloudAIConsent = true
            return
        }

        chatModeManager.setMode(mode)
        // If setMode refused (network error, missing API key, pending onboarding),
        // surface the manager's error instead of failing silently.
        guard chatModeManager.currentMode == mode else {
            switchErrorMessage = chatModeManager.error?.localizedDescription
                ?? String(localized: "chat_workspace.switcher.error.generic", defaultValue: "このモードに切り替えられませんでした")
            return
        }
        dismiss()
    }

    private func selectCloudProvider(_ provider: CloudProvider) {
        switchErrorMessage = nil
        switchErrorNeedsAPIKey = false

        // Unconfigured providers point to Settings — never fail silently or
        // attempt any request without a key.
        guard KeychainManager.shared.hasAPIKey(for: provider.apiKeyProvider) else {
            switchErrorMessage = String(
                format: String(localized: "chat_workspace.switcher.provider.needs_key.error", defaultValue: "%@ のAPIキーが未設定です。設定 → APIキーから追加してください。"),
                provider.displayName
            )
            switchErrorNeedsAPIKey = true
            return
        }

        // Provider-scoped consent gates even the already-active provider:
        // tapping re-opens model selection only after consent exists.
        let isActiveProvider = chatModeManager.currentMode == .genius
            && chatModeManager.selectedCloudProvider == provider
        if CloudAIConsent.requiresConsentPrompt(for: .external(provider)) {
            pendingCloudProvider = provider
            showCloudAIConsent = true
            return
        }

        // Already active and consented: tapping again opens explicit model
        // selection instead of re-activating.
        if isActiveProvider {
            showingModelSelectorFor = provider
            return
        }

        activateCloudProvider(provider)
    }

    /// Activates genius mode with the given provider through the manager.
    /// Only called after the provider-scoped consent is confirmed — including
    /// when the provider is already the active one (consent gates any
    /// continued use, not just switching). No network request is made here.
    private func activateCloudProvider(_ provider: CloudProvider) {
        guard networkMonitor.isConnected else {
            switchErrorMessage = String(localized: "connection_settings.offline")
            return
        }
        chatModeManager.setCloudProvider(provider)
        chatModeManager.setMode(.genius)
        if chatModeManager.currentMode == .genius {
            dismiss()
        } else {
            switchErrorMessage = chatModeManager.error?.localizedDescription
                ?? String(localized: "chat_workspace.switcher.error.generic", defaultValue: "このモードに切り替えられませんでした")
        }
    }

    private func selectLocalModel(_ modelId: String) {
        switchErrorMessage = nil
        // Already loaded
        if appState.currentModelId == modelId && appState.isModelLoaded {
            chatModeManager.setMode(.local)
            dismiss()
            return
        }

        // AppState.loadModel intentionally skips loading outside local mode.
        // Switch first so a cloud -> local selection actually loads the model.
        chatModeManager.setMode(.local)
        isLoadingModel = true
        loadingModelId = modelId
        Task {
            do {
                try await appState.loadModel(named: modelId)
                dismiss()
            } catch {
                logError("ModelSwitcher", "Failed to load model \(modelId): \(error.localizedDescription)")
                // Surface the load failure — never fail silently.
                switchErrorMessage = String(
                    format: String(localized: "chat_workspace.switcher.error.model_load", defaultValue: "モデルを読み込めませんでした: %@"),
                    error.localizedDescription
                )
            }
            isLoadingModel = false
            loadingModelId = nil
        }
    }
}
