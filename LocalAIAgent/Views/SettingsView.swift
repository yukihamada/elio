import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var syncManager: SyncManager
    @ObservedObject private var modelLoader = ModelLoader.shared
    @StateObject private var languageManager = LanguageManager.shared
    @Environment(\.dismiss) private var dismiss
    @State private var loadingModelId: String?
    @State private var pendingDownload: ModelLoader.ModelInfo?
    @State private var showDownloadConfirmation = false
    @State private var modelError: String?
    @State private var showMoreModels = false
    @State private var showLanguageChangeAlert = false
    @State private var showingPromptEditor = false
    @State private var showingChatWebLogin = false
    @State private var showingChatWebModelSelector = false
    @AppStorage("custom_system_prompt") private var customSystemPrompt: String = ""
    @AppStorage("chatwebModeEnabled") private var chatwebModeEnabled: Bool = false
    @AppStorage("cloudAIConsentGiven") private var cloudAIConsentGiven: Bool = false
    @State private var showCloudAIConsent = false
    @State private var showDeveloperDashboard = UserDefaults.standard.bool(forKey: "showDeveloperDashboard")
    @State private var showingTokenEconomyDashboard = false
    @State private var showingUpgradeElioProView = false
    @StateObject private var subscriptionManager = SubscriptionManager.shared
    @State private var showParentalAuth = false

    // Apply the same device recommendation used by onboarding.
    private func modelsForCategory(_ category: ModelCategory) -> [ModelLoader.ModelInfo] {
        modelLoader.getModels(in: category, for: modelLoader.deviceTier)
    }

    // Categories to show (excluding empty ones)
    private var visibleCategories: [ModelCategory] {
        ModelCategory.allCases.filter { !modelsForCategory($0).isEmpty }
    }

    // Main categories (always expanded)
    private var mainCategories: [ModelCategory] {
        [.recommended, .japanese, .efficient, .vision]
    }

    // Total downloaded size
    private var totalDownloadedSizeText: String {
        let totalBytes = modelLoader.totalDownloadedSize()
        return ModelLoader.formatSize(totalBytes)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                // Background
                Color.chatBackgroundDynamic
                    .ignoresSafeArea()

                ScrollView(.vertical, showsIndicators: true) {
                    VStack(spacing: 24) {
                        // Header
                        headerView
                            .padding(.top, 8)

                        // chatweb.ai Mode Section
                        chatwebSection

                        // Model Section
                        modelSection

                        // Parental Control Section
                        parentalControlSection

                        // Inference Mode Section
                        inferenceModeSection

                        // ChatWeb Section
                        chatWebSection

                        // API Keys Section
                        apiKeysSection

                        // Appearance Section
                        appearanceSection

                        // Voice Section
                        voiceSection

                        // Language Section
                        languageSection

                        // Agent Section
                        agentSection

                        // System Prompt Section
                        systemPromptSection

                        // MCP Server Section
                        mcpSection

                        // Skill Marketplace Section
                        skillMarketplaceSection

                        // Curator Section
                        curatorSection

                        // Inference Server Section (iPhone & Mac)
                        inferenceServerSection

                        #if targetEnvironment(macCatalyst)
                        // Mac Server Dashboard
                        macServerSection
                        #endif

                        // Developer Dashboard (hidden, accessible via 10 taps)
                        if showDeveloperDashboard {
                            developerDashboardSection
                        }

                        // About Section
                        aboutSection

                        // Feedback Section
                        feedbackSection

                        // Reset Section
                        resetSection

                        // Privacy Badge
                        privacyBadge
                            .padding(.bottom, 20)
                    }
                    .padding(.horizontal, 20)
                    .frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .navigationTitle(String(localized: "settings.title"))
            .alert(String(localized: "model.download.confirm.title"), isPresented: $showDownloadConfirmation) {
                Button(String(localized: "common.cancel"), role: .cancel) { pendingDownload = nil }
                Button(String(localized: "model.action.download")) {
                    guard let model = pendingDownload else { return }
                    pendingDownload = nil
                    if model.isMLX {
                        loadLocalModel(model)
                    } else {
                        Task {
                            do {
                                try await modelLoader.downloadModel(model)
                            } catch {
                                modelError = error.localizedDescription
                            }
                        }
                    }
                }
            } message: {
                if let model = pendingDownload {
                    Text(String(format: String(localized: model.isMLX ? "model.download.confirm.mlx" : "model.download.confirm.message"), model.name, ModelLoader.formatSize(model.sizeBytes)))
                }
            }
            .alert(String(localized: "model.operation.error"), isPresented: Binding(
                get: { modelError != nil },
                set: { if !$0 { modelError = nil } }
            )) {
                Button(String(localized: "common.ok")) { modelError = nil }
            } message: {
                Text(modelError ?? "")
            }
            #if !targetEnvironment(macCatalyst)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(String(localized: "common.done")) { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
    }

    // MARK: - Header

    private var headerView: some View {
        VStack(spacing: 16) {
            ZStack {
                Circle()
                    .fill(
                        .linearGradient(
                            colors: [.purple.opacity(0.15), .blue.opacity(0.15)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 88, height: 88)

                Circle()
                    .fill(.ultraThinMaterial)
                    .frame(width: 88, height: 88)

                Image(systemName: "cpu.fill")
                    .font(.system(size: 36, weight: .medium))
                    .foregroundStyle(.linearGradient(
                        colors: [.purple, .blue],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ))
                    .symbolEffect(.pulse, isActive: appState.isModelLoaded)
            }
            .shadow(color: .purple.opacity(0.2), radius: 16, y: 4)

            VStack(spacing: 6) {
                Text("ElioChat")
                    .font(.system(size: 24, weight: .bold, design: .rounded))

                if appState.isModelLoaded, let modelName = appState.currentModelName {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(.green)
                            .frame(width: 8, height: 8)
                            .shadow(color: .green.opacity(0.5), radius: 4)
                        Text(modelName)
                            .font(.system(size: 14, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(
                        Capsule()
                            .fill(Color.cardBackground)
                    )
                    .overlay(
                        Capsule()
                            .stroke(Color.subtleSeparator, lineWidth: 0.5)
                    )
                } else {
                    Text(String(localized: "chat.model.not.loaded"))
                        .font(.system(size: 14, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 8)
    }

    // MARK: - Model Section

    private var modelSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Header with device tier and total size
            HStack {
                ModernSectionHeader(title: String(localized: "settings.model.section"), icon: "brain.head.profile", gradient: [.purple, .indigo])

                Spacer()

                // Total downloaded size badge
                if modelLoader.totalDownloadedSize() > 0 {
                    HStack(spacing: 4) {
                        Image(systemName: "internaldrive.fill")
                            .font(.system(size: 10))
                        Text(totalDownloadedSizeText)
                    }
                    .font(.system(size: 11, weight: .medium))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.purple.opacity(0.1))
                    .foregroundStyle(.purple)
                    .clipShape(Capsule())
                }
            }

            // When chatweb mode is active, show notice instead of local model list
            if chatwebModeEnabled {
                HStack(spacing: 12) {
                    Image(systemName: "cloud.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(.indigo)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(String(localized: "settings.model.chatweb_active", defaultValue: "chatweb.ai モードが有効です"))
                            .font(.system(size: 15, weight: .medium))
                        Text(String(localized: "settings.model.chatweb_active.desc", defaultValue: "クラウドモデルを使用中のため、ローカルモデルの選択は無効です。上のChatWebセクションからモデルを変更できます。"))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 16)
                        .fill(Color.indigo.opacity(0.08))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(Color.indigo.opacity(0.2), lineWidth: 1)
                )
            } else {

            // Device tier indicator
            HStack(spacing: 6) {
                Image(systemName: "cpu")
                    .font(.system(size: 11))
                Text(modelLoader.deviceTier.displayName)
                Text("•")
                Text(String(format: String(localized: "settings.model.recommended"), modelLoader.getRecommendedTextModel(for: modelLoader.deviceTier)?.name ?? modelLoader.deviceTier.recommendedModelSize))
                    .accessibilityIdentifier("localModelRecommendation")
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.secondary)
            .padding(.leading, 4)

            // Main categories (always shown)
            ForEach(mainCategories, id: \.self) { category in
                let models = modelsForCategory(category)
                if !models.isEmpty {
                    categorySection(category: category, models: models)
                }
            }

            // Others section (collapsible)
            let othersModels = modelsForCategory(.others)
            if !othersModels.isEmpty {
                VStack(spacing: 10) {
                    Button(action: {
                        withAnimation(.spring(response: 0.3)) {
                            showMoreModels.toggle()
                        }
                    }) {
                        HStack(spacing: 8) {
                            Image(systemName: showMoreModels ? "chevron.up" : "chevron.down")
                                .font(.system(size: 12, weight: .semibold))
                            Text(showMoreModels
                                 ? String(localized: "settings.model.show.less")
                                 : "その他 (\(othersModels.count))")
                                .font(.system(size: 14, weight: .medium))
                        }
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(
                            RoundedRectangle(cornerRadius: 12)
                                .fill(Color(.tertiarySystemBackground))
                        )
                    }

                    if showMoreModels {
                        ForEach(othersModels) { model in
                            modelCard(for: model)
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                    }
                }
            }

            Text(String(localized: "settings.model.local.execution"))
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)

            } // end else (not chatwebModeEnabled)
        }
    }

    // Category section with header
    private func categorySection(category: ModelCategory, models: [ModelLoader.ModelInfo]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            // Category header
            HStack(spacing: 6) {
                Image(systemName: categoryIcon(for: category))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(categoryColor(for: category))
                Text(category.displayName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.leading, 4)

            ForEach(models) { model in
                modelCard(for: model)
            }
        }
    }

    private func categoryIcon(for category: ModelCategory) -> String {
        switch category {
        case .recommended: return "star.fill"
        case .japanese: return "character.ja"
        case .vision: return "camera.fill"
        case .efficient: return "bolt.fill"
        case .others: return "ellipsis.circle"
        }
    }

    private func categoryColor(for category: ModelCategory) -> Color {
        switch category {
        case .recommended: return .orange
        case .japanese: return .red
        case .vision: return .blue
        case .efficient: return .green
        case .others: return .gray
        }
    }

    private func modelCard(for model: ModelLoader.ModelInfo) -> some View {
        SettingsModelCard(
            model: model,
            isDownloaded: modelLoader.isModelDownloaded(model.id),
            isLoaded: appState.isModelLoaded && appState.currentModelId == model.id,
            isRecommended: modelLoader.getRecommendedTextModel(for: modelLoader.deviceTier)?.id == model.id,
            isTooHeavy: false, // Already filtered out
            downloadProgress: modelLoader.downloadProgress[model.id],
            loadingProgress: loadingModelId == model.id ? appState.loadingProgress : nil,
            onDownload: {
                pendingDownload = model
                showDownloadConfirmation = true
            },
            onLoad: {
                if model.isMLX {
                    // Hub loading can download weights even though isModelDownloaded returns true.
                    pendingDownload = model
                    showDownloadConfirmation = true
                } else {
                    loadLocalModel(model)
                }
            },
            onDelete: {
                if appState.currentModelName == model.name {
                    appState.unloadModel()
                }
                do {
                    try modelLoader.deleteModel(model.id)
                } catch {
                    modelError = error.localizedDescription
                }
            }
        )
        .disabled(loadingModelId != nil || appState.isGenerating)
    }

    private func loadLocalModel(_ model: ModelLoader.ModelInfo) {
        guard loadingModelId == nil, !appState.isGenerating else { return }
        loadingModelId = model.id
        ChatModeManager.shared.setMode(.local)
        Task {
            defer { loadingModelId = nil }
            do {
                try await appState.loadModel(named: model.id)
                dismiss()
            } catch {
                modelError = error.localizedDescription
            }
        }
    }

    // MARK: - chatweb.ai Mode Section

    private var chatwebSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            ModernSectionHeader(title: "chatweb.ai", icon: "cloud.fill", gradient: [.indigo, .blue])

            VStack(spacing: 0) {
                // Main toggle
                Toggle(isOn: $chatwebModeEnabled) {
                    HStack(spacing: 12) {
                        Image(systemName: "cloud.fill")
                            .font(.system(size: 18))
                            .foregroundStyle(.indigo)
                            .frame(width: 28)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(String(localized: "chatweb.toggle.title", defaultValue: "chatweb.ai モード"))
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(.primary)

                            Text(String(localized: "chatweb.toggle.subtitle", defaultValue: "高速・セキュアなクラウドAI"))
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .toggleStyle(.switch)
                .tint(.indigo)
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .onChange(of: chatwebModeEnabled) { _, newValue in
                    if newValue {
                        if cloudAIConsentGiven {
                            ChatModeManager.shared.setMode(.chatweb)
                        } else {
                            // Revert toggle and show consent dialog
                            chatwebModeEnabled = false
                            showCloudAIConsent = true
                        }
                    } else {
                        ChatModeManager.shared.setMode(.local)
                    }
                }
                .sheet(isPresented: $showCloudAIConsent) {
                    CloudAIConsentView(
                        onAgree: {
                            cloudAIConsentGiven = true
                            chatwebModeEnabled = true
                            ChatModeManager.shared.setMode(.chatweb)
                            showCloudAIConsent = false
                        },
                        onCancel: {
                            showCloudAIConsent = false
                        }
                    )
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.hidden)
                }

                if chatwebModeEnabled {
                    Divider()
                        .padding(.leading, 56)

                    // Connection status indicator
                    HStack(spacing: 12) {
                        Image(systemName: "checkmark.icloud.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(.indigo)
                            .frame(width: 28)

                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(.indigo)
                                    .frame(width: 8, height: 8)
                                    .shadow(color: .indigo.opacity(0.5), radius: 4)
                                Text(String(localized: "chatweb.status.connected", defaultValue: "chatweb.ai に接続中"))
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(.indigo)
                            }

                            VStack(alignment: .leading, spacing: 2) {
                                chatwebDetailRow(
                                    icon: "bolt.fill",
                                    text: String(localized: "chatweb.detail.fast", defaultValue: "高速レスポンス")
                                )
                                chatwebDetailRow(
                                    icon: "lock.shield.fill",
                                    text: String(localized: "chatweb.detail.secure", defaultValue: "暗号化通信・セキュア")
                                )
                                chatwebDetailRow(
                                    icon: "sparkles",
                                    text: String(localized: "chatweb.detail.multi_model", defaultValue: "マルチモデル対応")
                                )
                            }
                        }

                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(Color.cardBackground)
                    .shadow(color: .black.opacity(0.04), radius: 8, y: 2)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(chatwebModeEnabled ? Color.indigo.opacity(0.3) : Color.subtleSeparator, lineWidth: chatwebModeEnabled ? 1.5 : 0.5)
            )

            Text(String(localized: "chatweb.description", defaultValue: "chatweb.ai モードでは高速かつセキュアなクラウドAIを利用できます。複数のLLMモデルを即座に切り替えて使えます。"))
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
        }
    }

    private func chatwebDetailRow(icon: String, text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .frame(width: 14)
            Text(text)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Parental Control Section

    private var parentalControlSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            ModernSectionHeader(
                title: String(localized: "settings.parental.section"),
                icon: "lock.shield.fill",
                gradient: [.red, .orange]
            )

            VStack(spacing: 0) {
                // Parental Control Enabled Toggle
                Toggle(isOn: Binding(
                    get: { appState.isParentalControlEnabled },
                    set: { newValue in
                        if newValue {
                            // 認証が必要 — トグルはまだONにしない
                            showParentalAuth = true
                        } else {
                            appState.isParentalControlEnabled = false
                        }
                    }
                )) {
                    Label(String(localized: "parental.enabled_toggle"), systemImage: "lock.shield.fill")
                }
                .tint(.red)
                .padding(.horizontal, 16)
                .padding(.vertical, 14)

                if appState.isParentalControlEnabled {
                    Divider().padding(.leading, 56)

                    // Filter Level Picker
                    Picker(selection: $appState.parentalControlFilterLevel) {
                        ForEach(ParentalControlFilterLevel.allCases) { level in
                            Text(level.localizedName).tag(level)
                        }
                    } label: {
                        Label(String(localized: "parental.filter_level"), systemImage: "line.horizontal.3.decrease.circle.fill")
                    }
                    .pickerStyle(.menu)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)

                    Divider().padding(.leading, 56)

                    // Child Age Input
                    HStack {
                        Label(String(localized: "parental.child_age"), systemImage: "person.fill")
                        Spacer()
                        TextField("", value: $appState.childAge, formatter: NumberFormatter())
                            .keyboardType(.numberPad)
                            .frame(width: 50)
                            .multilineTextAlignment(.trailing)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)

                    Divider().padding(.leading, 56)

                    // Blocked Keywords Navigation Link
                    NavigationLink(destination: BlockedKeywordsView().environmentObject(appState)) {
                        HStack {
                            Label(String(localized: "parental.blocked_keywords"), systemImage: "text.badge.xmark")
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                    }
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(Color(.secondarySystemBackground))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(Color.subtleSeparator, lineWidth: 0.5)
            )
        }
    }

    // MARK: - Inference Mode Section

    private var inferenceModeSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            ModernSectionHeader(title: String(localized: "inference.mode.title"), icon: "bolt.fill", gradient: [.yellow, .orange])

            VStack(spacing: 0) {
                ForEach(Array(InferenceMode.allCases.enumerated()), id: \.element) { index, mode in
                    Button(action: {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            appState.setInferenceMode(mode)
                        }
                    }) {
                        HStack(spacing: 12) {
                            Image(systemName: mode.icon)
                                .font(.system(size: 18))
                                .foregroundStyle(mode == appState.inferenceMode ? .primary : .secondary)
                                .frame(width: 28)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(mode.displayName)
                                    .font(.system(size: 15))
                                    .foregroundStyle(.primary)

                                Text(mode.description)
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            if mode == appState.inferenceMode {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(.blue)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                    }
                    .buttonStyle(.plain)

                    if index < InferenceMode.allCases.count - 1 {
                        Divider()
                            .padding(.leading, 56)
                    }
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(Color.cardBackground)
                    .shadow(color: .black.opacity(0.04), radius: 8, y: 2)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(Color.subtleSeparator, lineWidth: 0.5)
            )
        }
    }

    // MARK: - ChatWeb Section

    private var chatWebSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            ModernSectionHeader(title: "ChatWeb", icon: "cloud.fill", gradient: [.indigo, .purple])

            VStack(spacing: 0) {
                if syncManager.isLoggedIn {
                    // Logged-in status
                    HStack(spacing: 12) {
                        Image(systemName: "person.crop.circle.fill")
                            .font(.system(size: 18))
                            .foregroundStyle(.indigo)
                            .frame(width: 28)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(syncManager.email)
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(.primary)

                            HStack(spacing: 6) {
                                Text(syncManager.planDisplayName)
                                    .font(.system(size: 11, weight: .semibold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(planColor.opacity(0.15))
                                    .foregroundStyle(planColor)
                                    .clipShape(Capsule())

                                Text(String(localized: "chatweb.credits.remaining",
                                            defaultValue: "\(syncManager.creditsRemaining) credits"))
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                            }
                        }

                        Spacer()

                        Button(action: {
                            syncManager.logout()
                            ChatModeManager.shared.setChatWebAuthToken(nil)
                        }) {
                            Text(String(localized: "chatweb.logout", defaultValue: "Logout"))
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(.red)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)

                    Divider()
                        .padding(.leading, 56)

                    // Model selection: opens a clean full-screen list (ChatWebModelSelectorView)
                    // instead of the old inline dropdown menu.
                    Button(action: { showingChatWebModelSelector = true }) {
                        HStack(spacing: 12) {
                            Image(systemName: "cpu")
                                .font(.system(size: 16))
                                .foregroundStyle(.secondary)
                                .frame(width: 28)

                            Text(String(localized: "chatweb.model", defaultValue: "Model"))
                                .font(.system(size: 15))
                                .foregroundStyle(.primary)

                            Spacer()

                            Text(ChatWebBackend.availableModels.first { $0.id == (syncManager.selectedChatWebModel ?? "auto") }?.name.replacingOccurrences(of: " ✦ Pro", with: "") ?? "Auto")
                                .font(.system(size: 14))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)

                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .sheet(isPresented: $showingChatWebModelSelector) {
                        ChatWebModelSelectorView(
                            selectedModel: Binding(
                                get: { syncManager.selectedChatWebModel ?? "auto" },
                                set: { newValue in
                                    syncManager.selectedChatWebModel = newValue == "auto" ? nil : newValue
                                    ChatModeManager.shared.setChatWebModel(newValue)
                                }
                            ),
                            isPro: subscriptionManager.subscriptionStatus == .elioPro,
                            onSelectRequiresPro: {
                                showingChatWebModelSelector = false
                                showingUpgradeElioProView = true
                            }
                        )
                    }

                    // Upgrade to ElioChat Pro (shown when not subscribed)
                    if subscriptionManager.subscriptionStatus != .elioPro {
                        Divider()
                            .padding(.leading, 56)

                        Button(action: { showingUpgradeElioProView = true }) {
                            HStack(spacing: 12) {
                                ZStack {
                                    Circle()
                                        .fill(LinearGradient(colors: [.green, .teal], startPoint: .topLeading, endPoint: .bottomTrailing))
                                        .frame(width: 28, height: 28)
                                    Image(systemName: "sparkles")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(.black)
                                }

                                VStack(alignment: .leading, spacing: 1) {
                                    Text("ElioChat Pro にアップグレード")
                                        .font(.system(size: 15, weight: .medium))
                                        .foregroundStyle(.primary)
                                    Text("Nemotron 9B 使い放題 ¥2,900/月")
                                        .font(.system(size: 12))
                                        .foregroundStyle(.secondary)
                                }

                                Spacer()

                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .sheet(isPresented: $showingUpgradeElioProView) {
                            UpgradeElioProView()
                                .environmentObject(syncManager)
                        }
                        .sheet(isPresented: $showParentalAuth) {
                            ParentalControlAuthView()
                                .environmentObject(appState)
                        }
                    }

                    // Credits remaining
                    Divider()
                        .padding(.leading, 56)

                    HStack(spacing: 12) {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(.indigo)
                            .frame(width: 28)

                        Text(String(localized: "chatweb.credits", defaultValue: "Credits"))
                            .font(.system(size: 15))
                            .foregroundStyle(.primary)

                        Spacer()

                        HStack(spacing: 4) {
                            Text("\(syncManager.creditsRemaining)")
                                .font(.system(size: 16, weight: .bold, design: .rounded))
                                .foregroundStyle(.indigo)
                            Text(String(localized: "chatweb.credits.unit", defaultValue: "remaining"))
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)

                    // Show last model used
                    if let lastModel = syncManager.lastModelUsed {
                        Divider()
                            .padding(.leading, 56)

                        HStack(spacing: 12) {
                            Image(systemName: "info.circle")
                                .font(.system(size: 16))
                                .foregroundStyle(.secondary)
                                .frame(width: 28)

                            Text(String(localized: "chatweb.last_model", defaultValue: "Last used"))
                                .font(.system(size: 14))
                                .foregroundStyle(.secondary)

                            Spacer()

                            Text(lastModel)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                    }

                    Divider()
                        .padding(.leading, 56)

                    // Refresh account info
                    Button(action: {
                        Task {
                            try? await syncManager.fetchMe()
                        }
                    }) {
                        HStack(spacing: 12) {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 16))
                                .foregroundStyle(.indigo)
                                .frame(width: 28)

                            Text(String(localized: "chatweb.refresh", defaultValue: "Refresh Account Info"))
                                .font(.system(size: 15))
                                .foregroundStyle(.indigo)

                            Spacer()
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)

                } else {
                    // Not logged in
                    Button(action: { showingChatWebLogin = true }) {
                        HStack(spacing: 12) {
                            Image(systemName: "person.badge.plus")
                                .font(.system(size: 18))
                                .foregroundStyle(.indigo)
                                .frame(width: 28)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(String(localized: "chatweb.signin", defaultValue: "Sign in to chatweb.ai"))
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundStyle(.primary)
                                Text(String(localized: "chatweb.signin.subtitle",
                                            defaultValue: "Sync conversations and use cloud AI credits"))
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                }

                Divider()
                    .padding(.leading, 56)

                // Link to chatweb.ai
                AboutLinkRow(
                    title: String(localized: "chatweb.manage", defaultValue: "Manage account on chatweb.ai"),
                    icon: "safari",
                    url: "https://chatweb.ai"
                )
            }
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(Color.cardBackground)
                    .shadow(color: .black.opacity(0.04), radius: 8, y: 2)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(Color.subtleSeparator, lineWidth: 0.5)
            )

            Text(String(localized: "chatweb.description",
                         defaultValue: "ChatWeb provides cloud AI with free credits. No API key required."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
        }
        .sheet(isPresented: $showingChatWebLogin) {
            ChatWebLoginView()
                .environmentObject(syncManager)
        }
    }

    /// Color for the current plan badge
    private var planColor: Color {
        switch syncManager.plan.lowercased() {
        case "pro": return .purple
        case "starter": return .blue
        default: return .gray
        }
    }

    // MARK: - API Keys Section

    @State private var showingAPIKeyInput: APIKeyProvider?
    @State private var apiKeyInput = ""
    @State private var showingModelSelector: CloudProvider?
    @State private var apiKeyError: String?
    @State private var confirmingAPIKeyDeletion = false
    @State private var selectedModels: [String: String] = [:]

    private var apiKeysSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            ModernSectionHeader(title: String(localized: "connection_settings.title"), icon: "key.fill", gradient: [.blue, .cyan])

            // Section description
            VStack(alignment: .leading, spacing: 8) {
                Text(String(localized: "connection_settings.subtitle"))
                    .font(.subheadline.bold())
                Text(String(localized: "connection_settings.detail"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 4)

            VStack(spacing: 0) {
                ForEach(APIKeyProvider.allCases) { provider in
                    VStack(spacing: 0) {
                        apiKeyRow(for: provider)

                        // Model selector button (only for providers with models)
                        if let cloudProvider = provider.toCloudProvider() {
                            Divider()
                                .padding(.leading, 56)

                            Button(action: { showingModelSelector = cloudProvider }) {
                                HStack(spacing: 12) {
                                    Image(systemName: "cpu")
                                        .font(.system(size: 18))
                                        .foregroundStyle(.secondary)
                                        .frame(width: 28)

                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(String(localized: "connection_settings.model"))
                                            .font(.system(size: 15))
                                            .foregroundStyle(.primary)

                                        Text(currentModelName(for: cloudProvider))
                                            .font(.system(size: 12))
                                            .foregroundStyle(.secondary)
                                    }

                                    Spacer()

                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(.secondary)
                                }
                                .padding()
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if provider != APIKeyProvider.allCases.last {
                        Divider()
                            .padding(.leading, 56)
                    }
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(Color(.secondarySystemBackground))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(Color.subtleSeparator, lineWidth: 0.5)
            )

            // Help link
            if let helpURL = URL(string: "https://docs.elio.love/api-keys") {
                Link(destination: helpURL) {
                    HStack {
                        Image(systemName: "questionmark.circle")
                        Text(String(localized: "connection_settings.help"))
                        Spacer()
                        Image(systemName: "arrow.up.right.square")
                    }
                    .font(.caption)
                    .foregroundStyle(.blue)
                    .padding(.horizontal, 4)
                }
            }
        }
        .sheet(item: $showingAPIKeyInput, onDismiss: {
            apiKeyInput = ""
            apiKeyError = nil
            confirmingAPIKeyDeletion = false
        }) { provider in
            apiKeyInputSheet(for: provider)
        }
        .sheet(item: $showingModelSelector) { cloudProvider in
            ModelSelectorView(
                provider: cloudProvider,
                selectedModel: Binding(
                    get: { currentModelId(for: cloudProvider) },
                    set: { newModelId in saveModel(newModelId, for: cloudProvider) }
                )
            )
        }
    }

    private func currentModelId(for provider: CloudProvider) -> String {
        let key = "selected_model_\(provider.rawValue)"
        return selectedModels[provider.rawValue] ?? UserDefaults.standard.string(forKey: key) ?? provider.defaultModel
    }

    private func currentModelName(for provider: CloudProvider) -> String {
        let modelId = currentModelId(for: provider)
        // Simple name extraction (just use the ID for now)
        return modelId
    }

    private func saveModel(_ modelId: String, for provider: CloudProvider) {
        let key = "selected_model_\(provider.rawValue)"
        UserDefaults.standard.set(modelId, forKey: key)
        selectedModels[provider.rawValue] = modelId
    }

    private func apiKeyRow(for provider: APIKeyProvider) -> some View {
        Button(action: {
            apiKeyInput = ""
            apiKeyError = nil
            showingAPIKeyInput = provider
        }) {
            HStack(spacing: 12) {
                // Icon
                Image(systemName: "key.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(KeychainManager.shared.hasAPIKey(for: provider) ? .green : .secondary)
                    .frame(width: 28)

                VStack(alignment: .leading, spacing: 4) {
                    Text(provider.displayName)
                        .font(.system(size: 15))
                        .foregroundStyle(.primary)

                    Text(String(localized: "connection_settings.keychain"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                if KeychainManager.shared.hasAPIKey(for: provider) {
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                        Text(String(localized: "connection_settings.configured"))
                            .font(.caption)
                            .foregroundStyle(.green)
                    }
                } else {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .padding()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func apiKeyInputSheet(for provider: APIKeyProvider) -> some View {
        NavigationView {
            VStack(spacing: 24) {
                // Header
                VStack(spacing: 12) {
                    Image(systemName: "key.fill")
                        .font(.system(size: 48))
                        .foregroundStyle(.blue)

                    Text(provider.displayName)
                        .font(.title2.bold())

                    Text(String(localized: "connection_settings.keychain"))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.top, 24)

                // Input
                VStack(alignment: .leading, spacing: 8) {
                    Text(String(localized: "connection_settings.key"))
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    if KeychainManager.shared.hasAPIKey(for: provider) {
                        HStack {
                            Text("••••••••••••••••••••")
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button(String(localized: "connection_settings.delete")) {
                                confirmingAPIKeyDeletion = true
                            }
                            .foregroundStyle(.red)
                        }
                        .padding()
                        .background(
                            RoundedRectangle(cornerRadius: 12)
                                .fill(Color(.tertiarySystemBackground))
                        )
                    } else {
                        SecureField(provider.placeholder, text: $apiKeyInput)
                            .textFieldStyle(.plain)
                            .font(.system(.body, design: .monospaced))
                            .padding()
                            .background(
                                RoundedRectangle(cornerRadius: 12)
                                    .fill(Color(.tertiarySystemBackground))
                            )
                            .autocapitalization(.none)
                            .autocorrectionDisabled()
                    }
                }

                // Get API Key link
                if let url = provider.helpURL {
                    Link(destination: url) {
                        HStack(spacing: 8) {
                            Image(systemName: "link")
                            Text(String(localized: "connection_settings.get_key"))
                            Image(systemName: "arrow.up.right.square")
                        }
                        .font(.subheadline)
                        .foregroundStyle(.blue)
                    }
                }

                Spacer()

                if let apiKeyError {
                    Text(apiKeyError)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("apiKeyError")
                }

                // Save button
                if !KeychainManager.shared.hasAPIKey(for: provider) {
                    Button(action: {
                        do {
                            try KeychainManager.shared.setAPIKey(apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines), for: provider)
                            apiKeyInput = ""
                            showingAPIKeyInput = nil
                        } catch {
                            apiKeyError = String(localized: "connection_settings.save_error")
                        }
                    }) {
                        Text(String(localized: "connection_settings.save"))
                            .font(.headline)
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(
                                RoundedRectangle(cornerRadius: 14)
                                    .fill(apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? Color.gray : Color.blue)
                            )
                    }
                    .disabled(apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding()
            .navigationTitle(String(localized: "connection_settings.key"))
            .confirmationDialog(String(localized: "connection_settings.delete_confirm"), isPresented: $confirmingAPIKeyDeletion, titleVisibility: .visible) {
                Button(String(localized: "connection_settings.delete"), role: .destructive) {
                    do {
                        try KeychainManager.shared.deleteAPIKey(for: provider)
                        apiKeyInput = ""
                        showingAPIKeyInput = nil
                    } catch {
                        apiKeyError = String(localized: "connection_settings.delete_error")
                    }
                }
            }
            #if !targetEnvironment(macCatalyst)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "common.close")) {
                        apiKeyInput = ""
                        showingAPIKeyInput = nil
                    }
                }
            }
        }
    }

    // MARK: - Appearance Section

    private var appearanceSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            ModernSectionHeader(title: String(localized: "settings.appearance.section"), icon: "paintbrush", gradient: [.indigo, .pink])

            VStack(spacing: 0) {
                ForEach(Array(AppTheme.allCases.enumerated()), id: \.element) { index, theme in
                    Button(action: {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            themeManager.currentTheme = theme
                        }
                    }) {
                        HStack(spacing: 12) {
                            Image(systemName: theme.icon)
                                .font(.system(size: 18))
                                .foregroundStyle(theme == themeManager.currentTheme ? .primary : .secondary)
                                .frame(width: 28)

                            Text(theme.displayName)
                                .font(.system(size: 15))
                                .foregroundStyle(.primary)

                            Spacer()

                            if theme == themeManager.currentTheme {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(.blue)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                    }
                    .buttonStyle(.plain)

                    if index < AppTheme.allCases.count - 1 {
                        Divider()
                            .padding(.leading, 56)
                    }
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(Color.cardBackground)
                    .shadow(color: .black.opacity(0.04), radius: 8, y: 2)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(Color.subtleSeparator, lineWidth: 0.5)
            )
        }
    }

    // MARK: - Voice Section

    @StateObject private var speechManager = SpeechManager.shared
    @StateObject private var voiceManager = VoiceSelectionManager.shared
    @State private var showingVoiceSelection = false

    private var voiceSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            ModernSectionHeader(title: String(localized: "settings.voice.section", defaultValue: "音声"), icon: "speaker.wave.2", gradient: [.teal, .cyan])

            VStack(spacing: 0) {
                // Voice Selection — navigate to voice picker
                Button(action: { showingVoiceSelection = true }) {
                    HStack(spacing: 12) {
                        Image(systemName: "person.wave.2")
                            .font(.system(size: 16))
                            .foregroundStyle(.teal)
                            .frame(width: 28)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(String(localized: "settings.voice.select", defaultValue: "ボイス選択"))
                                .font(.system(size: 15))
                                .foregroundStyle(.primary)

                            Text(voiceManager.selectedVoiceId)
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                }
                .buttonStyle(.plain)

                Divider()
                    .padding(.leading, 56)

                // Kokoro TTS Toggle
                Toggle(isOn: $speechManager.useKokoroTTS) {
                    HStack(spacing: 12) {
                        Image(systemName: "waveform")
                            .font(.system(size: 16))
                            .foregroundStyle(.secondary)
                            .frame(width: 28)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(String(localized: "settings.voice.kokoro", defaultValue: "高品質音声 (Kokoro)"))
                                .font(.system(size: 15))
                                .foregroundStyle(.primary)

                            if speechManager.isKokoroReady {
                                Text(String(localized: "settings.voice.kokoro.ready", defaultValue: "ダウンロード済み"))
                                    .font(.system(size: 12))
                                    .foregroundStyle(.green)
                            } else if speechManager.isDownloadingTTS {
                                HStack(spacing: 4) {
                                    ProgressView()
                                        .scaleEffect(0.7)
                                    Text("ダウンロード中... \(Int(speechManager.ttsDownloadProgress * 100))%")
                                        .font(.system(size: 12))
                                        .foregroundStyle(.blue)
                                }
                            } else {
                                Text(String(localized: "settings.voice.kokoro.not.ready", defaultValue: "未ダウンロード (87MB)"))
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .toggleStyle(.switch)
                .padding(.horizontal, 16)
                .padding(.vertical, 14)

                // Download button if not downloaded and not downloading
                if !speechManager.isKokoroReady && !speechManager.isDownloadingTTS {
                    Divider()
                        .padding(.leading, 56)

                    Button(action: {
                        Task {
                            await speechManager.downloadKokoroTTS()
                        }
                    }) {
                        HStack(spacing: 12) {
                            Image(systemName: "arrow.down.circle.fill")
                                .font(.system(size: 16))
                                .foregroundStyle(.teal)
                                .frame(width: 28)

                            Text("今すぐダウンロード")
                                .font(.system(size: 15))
                                .foregroundStyle(.teal)

                            Spacer()

                            Text("87MB")
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                }

                // Download progress bar
                if speechManager.isDownloadingTTS {
                    ProgressView(value: speechManager.ttsDownloadProgress)
                        .progressViewStyle(.linear)
                        .tint(.teal)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 14)
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(Color.cardBackground)
                    .shadow(color: .black.opacity(0.04), radius: 8, y: 2)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(Color.subtleSeparator, lineWidth: 0.5)
            )

            Text(String(localized: "settings.voice.description", defaultValue: "オフにするとシステム音声（AVSpeechSynthesizer）を使用します。"))
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)

            // Reset TTS model button (show when downloaded or if there might be corrupted data)
            if speechManager.isKokoroReady || KokoroTTSManager.shared.isModelDownloaded {
                Button(action: {
                    KokoroTTSManager.shared.resetModel()
                }) {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.system(size: 14))
                        Text(String(localized: "settings.voice.reset", defaultValue: "音声モデルをリセット"))
                            .font(.system(size: 14))
                    }
                    .foregroundStyle(.red)
                    .padding(.vertical, 8)
                }
                .padding(.horizontal, 4)
            }
        }
        .sheet(isPresented: $showingVoiceSelection) {
            VoiceSelectionView()
                .environmentObject(syncManager)
        }
    }

    // MARK: - Language Section

    private var languageSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            ModernSectionHeader(title: String(localized: "settings.language.section"), icon: "globe", gradient: [.cyan, .blue])

            VStack(spacing: 0) {
                ForEach(Array(AppLanguage.allCases.enumerated()), id: \.element) { index, language in
                    Button(action: {
                        if language != languageManager.currentLanguage {
                            languageManager.currentLanguage = language
                            showLanguageChangeAlert = true
                        }
                    }) {
                        HStack(spacing: 12) {
                            Image(systemName: language.icon)
                                .font(.system(size: 18))
                                .foregroundStyle(language == languageManager.currentLanguage ? .primary : .secondary)
                                .frame(width: 28)

                            Text(language.displayName)
                                .font(.system(size: 15))
                                .foregroundStyle(.primary)

                            Spacer()

                            if language == languageManager.currentLanguage {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(.blue)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                    }
                    .buttonStyle(.plain)

                    if index < AppLanguage.allCases.count - 1 {
                        Divider()
                            .padding(.leading, 56)
                    }
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(Color.cardBackground)
                    .shadow(color: .black.opacity(0.04), radius: 8, y: 2)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(Color.subtleSeparator, lineWidth: 0.5)
            )

            Text(String(localized: "settings.language.restart.hint"))
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
        }
        .alert(String(localized: "settings.language.changed.title"), isPresented: $showLanguageChangeAlert) {
            Button(String(localized: "common.ok")) {}
        } message: {
            Text(String(localized: "settings.language.changed.message"))
        }
    }

    // MARK: - Agent Section

    @State private var showingAgentList = false

    private var agentSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            ModernSectionHeader(title: "エージェント", icon: "brain", gradient: [.indigo, .purple])

            Button(action: { showingAgentList = true }) {
                HStack(spacing: 12) {
                    if let agent = AgentManager.shared.selectedAgent {
                        ZStack {
                            Circle()
                                .fill(agent.color.opacity(0.15))
                                .frame(width: 36, height: 36)
                            Image(systemName: agent.icon)
                                .font(.system(size: 16))
                                .foregroundStyle(agent.color)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(agent.name)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.primary)
                            Text(agent.description)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    } else {
                        Image(systemName: "sparkles")
                            .foregroundStyle(.indigo)
                        Text("エージェントを選択")
                            .foregroundStyle(.primary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(12)
            }
            .buttonStyle(.plain)
            .modernCard(cornerRadius: 16)

            Text("エージェントごとに異なるプロンプト・ツール・性格を設定できます")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
        }
        .sheet(isPresented: $showingAgentList) {
            AgentListView()
        }
    }

    // MARK: - System Prompt Section

    private var systemPromptSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            ModernSectionHeader(title: String(localized: "settings.prompt.section"), icon: "text.bubble", gradient: [.purple, .pink])

            Button(action: { showingPromptEditor = true }) {
                ModernSettingsRow(icon: "pencil.and.outline", iconColor: .purple, title: String(localized: "settings.prompt.edit"), subtitle: customSystemPrompt.isEmpty ? String(localized: "settings.prompt.default") : String(localized: "settings.prompt.custom")) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .buttonStyle(.plain)
            .modernCard(cornerRadius: 16)

            Text(String(localized: "settings.prompt.hint"))
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
        }
        .sheet(isPresented: $showingPromptEditor) {
            SystemPromptEditorView(customPrompt: $customSystemPrompt)
        }
    }

    // MARK: - Mac Server Section

    #if targetEnvironment(macCatalyst)
    private var macServerSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            ModernSectionHeader(title: String(localized: "mac.settings.server.section", defaultValue: "Mac Server"), icon: "server.rack", gradient: [.blue, .cyan])

            NavigationLink(destination: ServerDashboardView()) {
                ModernSettingsRow(icon: "server.rack", iconColor: .blue, title: String(localized: "mac.settings.server.dashboard", defaultValue: "Server Dashboard"), subtitle: String(localized: "mac.settings.server.description", defaultValue: "P2P server status and token earnings")) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .buttonStyle(.plain)
            .modernCard(cornerRadius: 16)
        }
    }
    #endif

    // MARK: - MCP Section (Smart Features)

    private var mcpSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            ModernSectionHeader(title: String(localized: "settings.tools.section"), icon: "puzzlepiece.extension", gradient: [.orange, .yellow])

            NavigationLink(destination: MCPServerListView()) {
                ModernSettingsRow(icon: "puzzlepiece.extension", iconColor: .orange, title: String(localized: "settings.mcp.servers"), subtitle: String(localized: "settings.mcp.servers.description")) {
                    HStack(spacing: 8) {
                        Text("\(appState.enabledMCPServers.count)" + String(localized: "settings.mcp.enabled.count.suffix", defaultValue: " enabled"))
                            .font(.system(size: 12, weight: .semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.orange.opacity(0.12))
                            .foregroundStyle(.orange)
                            .clipShape(Capsule())

                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            .buttonStyle(.plain)
            .modernCard(cornerRadius: 16)
        }
    }

    // MARK: - Skill Marketplace Section

    @State private var showingSkillMarketplace = false
    @State private var showingCuratorProfile = false
    @State private var showingOGVerification = false
    @StateObject private var curatorManagerRef = CuratorManager.shared

    private var skillMarketplaceSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            ModernSectionHeader(title: String(localized: "settings.skills.section", defaultValue: "スキルストア"), icon: "storefront", gradient: [.purple, .pink])

            Button(action: { showingSkillMarketplace = true }) {
                ModernSettingsRow(icon: "storefront", iconColor: .purple, title: String(localized: "settings.skills.marketplace", defaultValue: "スキルストア"), subtitle: String(localized: "settings.skills.marketplace.description", defaultValue: "AIスキルを追加・管理")) {
                    HStack(spacing: 8) {
                        let installedCount = SkillMarketplaceManager.shared.installedSkills.count
                        if installedCount > 0 {
                            Text("\(installedCount)" + String(localized: "settings.skills.installed.count.suffix", defaultValue: " installed"))
                                .font(.system(size: 12, weight: .semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.purple.opacity(0.12))
                                .foregroundStyle(.purple)
                                .clipShape(Capsule())
                        }

                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            .buttonStyle(.plain)
            .modernCard(cornerRadius: 16)

            Text(String(localized: "settings.skills.description", defaultValue: "コミュニティのスキルをインストールして、AIの機能を拡張できます。"))
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
        }
        .sheet(isPresented: $showingSkillMarketplace) {
            SkillMarketplaceView()
        }
    }

    // MARK: - Curator Section

    private var curatorSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            ModernSectionHeader(
                title: String(localized: "settings.curator.section", defaultValue: "Curator"),
                icon: "shield.checkered",
                gradient: curatorManagerRef.isOGVerified ? [Color.ogGold, Color.ogAmber] : [.purple, .blue]
            )

            VStack(spacing: 0) {
                // Curator profile / application
                Button(action: { showingCuratorProfile = true }) {
                    HStack(spacing: 14) {
                        // Badge icon
                        if curatorManagerRef.isOGVerified {
                            OGBadgeView(badgeType: .ogFounder, size: .small)
                                .frame(width: 34, height: 34)
                        } else if curatorManagerRef.isCurator {
                            Image(systemName: "shield.checkered")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 34, height: 34)
                                .background(
                                    RoundedRectangle(cornerRadius: 9)
                                        .fill(
                                            LinearGradient(
                                                colors: [.purple, .blue],
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            )
                                        )
                                )
                        } else {
                            Image(systemName: "shield.checkered")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 34, height: 34)
                                .background(
                                    RoundedRectangle(cornerRadius: 9)
                                        .fill(
                                            LinearGradient(
                                                colors: [.gray, .gray.opacity(0.8)],
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            )
                                        )
                                )
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 4) {
                                Text(curatorManagerRef.isCurator
                                     ? String(localized: "settings.curator.active", defaultValue: "Curator Active")
                                     : String(localized: "settings.curator.apply", defaultValue: "キュレーターになる"))
                                    .font(.system(size: 16, weight: .medium))

                                if curatorManagerRef.isOGVerified {
                                    Text("OG")
                                        .font(.system(size: 9, weight: .bold))
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 2)
                                        .background(Color.ogGold.opacity(0.2))
                                        .foregroundStyle(Color.ogGold)
                                        .clipShape(Capsule())
                                }
                            }

                            Text(curatorManagerRef.isCurator
                                 ? String(localized: "settings.curator.active.description", defaultValue: "スキルの品質審査を行う")
                                 : String(localized: "settings.curator.apply.description", defaultValue: "スキルマーケットプレイスの審査員"))
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        HStack(spacing: 8) {
                            if curatorManagerRef.isCurator && curatorManagerRef.pendingSkills.count > 0 {
                                Text("\(curatorManagerRef.pendingSkills.count)")
                                    .font(.system(size: 12, weight: .semibold))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color.orange.opacity(0.12))
                                    .foregroundStyle(.orange)
                                    .clipShape(Capsule())
                            }

                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .padding(.vertical, 12)
                    .padding(.horizontal, 16)
                }
                .buttonStyle(.plain)

                // OG Verification (subtle Easter egg)
                if !curatorManagerRef.isOGVerified {
                    Divider()
                        .padding(.leading, 56)

                    Button(action: { showingOGVerification = true }) {
                        HStack(spacing: 12) {
                            NounsGlassesShape()
                                .fill(Color.ogGold.opacity(0.6))
                                .frame(width: 20, height: 8)
                                .frame(width: 28)

                            Text(String(localized: "settings.og.verify", defaultValue: "HamaDAO OG?"))
                                .font(.system(size: 14))
                                .foregroundStyle(Color.ogGold.opacity(0.7))

                            Spacer()

                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                    }
                    .buttonStyle(.plain)
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(Color.cardBackground)
                    .shadow(color: .black.opacity(0.04), radius: 8, y: 2)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(curatorManagerRef.isOGVerified ? Color.ogGold.opacity(0.3) : Color.subtleSeparator, lineWidth: curatorManagerRef.isOGVerified ? 1 : 0.5)
            )
        }
        .sheet(isPresented: $showingCuratorProfile) {
            CuratorProfileView()
        }
        .sheet(isPresented: $showingOGVerification) {
            OGVerificationView()
        }
    }

    // MARK: - Inference Server Section

    private var inferenceServerSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            ModernSectionHeader(
                title: String(localized: "settings.inference.server", defaultValue: "推論サーバー"),
                icon: "server.rack",
                gradient: [.blue, .purple]
            )

            NavigationLink(destination: InferenceServerSettingsView()) {
                ModernSettingsRow(
                    icon: "server.rack",
                    iconColor: .blue,
                    title: String(localized: "settings.inference.server.title", defaultValue: "GPUを共有してトークンを獲得"),
                    subtitle: String(localized: "settings.inference.server.subtitle", defaultValue: "他のユーザーのAIリクエストを処理")
                ) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .buttonStyle(.plain)
            .modernCard(cornerRadius: 16)
        }
    }

    // MARK: - Developer Dashboard Section

    private var developerDashboardSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "chart.xyaxis.line")
                    .foregroundStyle(.purple)
                Text("開発者ダッシュボード")
                    .font(.headline)
            }

            Button(action: { showingTokenEconomyDashboard = true }) {
                HStack(spacing: 12) {
                    Image(systemName: "chart.bar.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(
                            LinearGradient(
                                colors: [.purple, .pink],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 10))

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Token Economy Dashboard")
                            .font(.system(size: 15, weight: .semibold))
                        Text("収益性・利用統計・最適化提案")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Image(systemName: "chevron.right")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .padding()
                .background(
                    RoundedRectangle(cornerRadius: 14)
                        .fill(Color(.tertiarySystemBackground))
                )
            }
            .buttonStyle(.plain)

            Text("💡 このセクションは開発者向けです")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
        }
        // .sheet(isPresented: $showingTokenEconomyDashboard) {
        //     TokenEconomyDashboardView()
        // }
    }

    // MARK: - About Section

    @State private var showingAbout = false
    @State private var feedbackOptIn = FeedbackManager.shared.isOptedIn
    @State private var showingResetAlert = false
    @State private var showingResetWithModelsAlert = false
    @State private var deleteModelsOnReset = false
    @State private var versionTapCount = 0
    @State private var versionTapTask: Task<Void, Never>?

    private var aboutSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            ModernSectionHeader(title: String(localized: "settings.about.section"), icon: "info.circle", gradient: [.blue, .indigo])

            VStack(spacing: 0) {
                // Version row with tap detection for developer dashboard
                Button(action: handleVersionTap) {
                    AboutRow(title: String(localized: "settings.version"), value: "1.0.0", icon: "number")
                }
                .buttonStyle(.plain)

                Divider()
                    .padding(.leading, 52)

                // About app link
                Button(action: { showingAbout = true }) {
                    HStack(spacing: 12) {
                        Image(systemName: "info.circle")
                            .font(.system(size: 16))
                            .foregroundStyle(.secondary)
                            .frame(width: 28)

                        Text(String(localized: "settings.about.app"))
                            .font(.system(size: 15))
                            .foregroundStyle(.primary)

                        Spacer()

                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                }

                Divider()
                    .padding(.leading, 52)

                AboutLinkRow(title: String(localized: "settings.about.mcp"), icon: "link", url: "https://modelcontextprotocol.io")
            }
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(Color.cardBackground)
                    .shadow(color: .black.opacity(0.04), radius: 8, y: 2)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(Color.subtleSeparator, lineWidth: 0.5)
            )
            .clipShape(RoundedRectangle(cornerRadius: 16))
        }
        .sheet(isPresented: $showingAbout) {
            AboutView()
        }
    }

    private func handleVersionTap() {
        versionTapCount += 1

        // Cancel previous reset task
        versionTapTask?.cancel()

        // Reset tap count after 2 seconds
        versionTapTask = Task {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            versionTapCount = 0
        }

        // Enable developer dashboard after 10 taps
        if versionTapCount >= 10 {
            showDeveloperDashboard = true
            UserDefaults.standard.set(true, forKey: "showDeveloperDashboard")
            versionTapCount = 0
            versionTapTask?.cancel()

            // Haptic feedback
            let generator = UINotificationFeedbackGenerator()
            generator.notificationOccurred(.success)
        }
    }

    // MARK: - Feedback Section

    private var feedbackSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            ModernSectionHeader(title: String(localized: "settings.feedback.section"), icon: "hand.thumbsup", gradient: [.pink, .red])

            VStack(spacing: 0) {
                Toggle(isOn: $feedbackOptIn) {
                    HStack(spacing: 12) {
                        Image(systemName: "chart.bar.xaxis")
                            .font(.system(size: 16))
                            .foregroundStyle(.secondary)
                            .frame(width: 28)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(String(localized: "settings.feedback.toggle"))
                                .font(.system(size: 15))
                                .foregroundStyle(.primary)
                        }
                    }
                }
                .toggleStyle(.switch)
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .onChange(of: feedbackOptIn) { _, newValue in
                    FeedbackManager.shared.isOptedIn = newValue
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(Color.cardBackground)
                    .shadow(color: .black.opacity(0.04), radius: 8, y: 2)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(Color.subtleSeparator, lineWidth: 0.5)
            )

            Text(String(localized: "settings.feedback.description"))
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
        }
    }

    // MARK: - Reset Section

    private var resetSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            ModernSectionHeader(title: String(localized: "settings.reset.section", defaultValue: "リセット"), icon: "arrow.counterclockwise", gradient: [.red, .orange])

            VStack(spacing: 0) {
                // Reset app (keep models)
                Button(action: { showingResetAlert = true }) {
                    HStack(spacing: 12) {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.system(size: 16))
                            .foregroundStyle(.orange)
                            .frame(width: 28)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(String(localized: "settings.reset.app", defaultValue: "アプリをリセット"))
                                .font(.system(size: 15))
                                .foregroundStyle(.primary)
                            Text(String(localized: "settings.reset.app.description", defaultValue: "チュートリアルや設定を初期化（モデルは保持）"))
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                }
                .buttonStyle(.plain)

                Divider()
                    .padding(.leading, 56)

                // Reset app with model deletion
                Button(action: { showingResetWithModelsAlert = true }) {
                    HStack(spacing: 12) {
                        Image(systemName: "trash")
                            .font(.system(size: 16))
                            .foregroundStyle(.red)
                            .frame(width: 28)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(String(localized: "settings.reset.all", defaultValue: "完全リセット"))
                                .font(.system(size: 15))
                                .foregroundStyle(.red)
                            Text(String(localized: "settings.reset.all.description", defaultValue: "全データとダウンロード済みモデルを削除"))
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                }
                .buttonStyle(.plain)
            }
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(Color.cardBackground)
                    .shadow(color: .black.opacity(0.04), radius: 8, y: 2)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(Color.subtleSeparator, lineWidth: 0.5)
            )

            Text(String(localized: "settings.reset.hint", defaultValue: "リセット後はアプリを再起動してください。チュートリアルから再開します。"))
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
        }
        .alert(String(localized: "settings.reset.confirm.title", defaultValue: "アプリをリセット"), isPresented: $showingResetAlert) {
            Button(String(localized: "common.cancel"), role: .cancel) {}
            Button(String(localized: "settings.reset.action", defaultValue: "リセット"), role: .destructive) {
                performReset(deleteModels: false)
            }
        } message: {
            Text(String(localized: "settings.reset.confirm.message", defaultValue: "会話履歴、設定、チュートリアル状態がリセットされます。ダウンロード済みのモデルは保持されます。"))
        }
        .alert(String(localized: "settings.reset.all.confirm.title", defaultValue: "完全リセット"), isPresented: $showingResetWithModelsAlert) {
            Button(String(localized: "common.cancel"), role: .cancel) {}
            Button(String(localized: "settings.reset.all.action", defaultValue: "全て削除"), role: .destructive) {
                performReset(deleteModels: true)
            }
        } message: {
            Text(String(localized: "settings.reset.all.confirm.message", defaultValue: "全てのデータとダウンロード済みモデルが削除されます。この操作は取り消せません。"))
        }
    }

    private func performReset(deleteModels: Bool) {
        // Unload current model
        appState.unloadModel()

        // Clear conversation history
        appState.clearAllConversations()

        // Reset onboarding state
        UserDefaults.standard.removeObject(forKey: "hasCompletedOnboarding")

        // Reset custom system prompt
        customSystemPrompt = ""

        // Reset MCP servers to default
        appState.enabledMCPServers = ["filesystem", "calendar", "reminders", "websearch", "weather", "notes"]

        // Reset feedback opt-in
        FeedbackManager.shared.isOptedIn = false
        feedbackOptIn = false

        // Reset language to system default
        LanguageManager.shared.currentLanguage = .system

        // Reset theme
        themeManager.currentTheme = .system

        // Reset inference mode
        appState.setInferenceMode(.auto)

        // Reset chatweb.ai mode
        chatwebModeEnabled = false
        ChatModeManager.shared.setMode(.local)

        // Clear notes
        UserDefaults.standard.removeObject(forKey: "elio_notes")

        // Delete models if requested
        if deleteModels {
            for model in modelLoader.availableModels {
                if modelLoader.isModelDownloaded(model.id) {
                    try? modelLoader.deleteModel(model.id)
                }
            }
        }

        // The app will show onboarding on next launch because hasCompletedOnboarding is false
    }

    // MARK: - Privacy Badge

    private var privacyBadge: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(Color.green.opacity(0.15))
                    .frame(width: 44, height: 44)

                Image(systemName: "airplane")
                    .font(.system(size: 20))
                    .foregroundStyle(.green)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(String(localized: "settings.privacy.badge"))
                    .font(.system(size: 14, weight: .semibold))

                Text(String(localized: "settings.privacy.description"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            // Checkmark indicating this is a feature
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 22))
                .foregroundStyle(.green)
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color.green.opacity(0.1))
                .overlay(
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(Color.green.opacity(0.2), lineWidth: 1)
                )
        )
    }
}

// MARK: - Section Header

struct SectionHeader: View {
    let title: String
    let icon: String
    let color: Color

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(color)

            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.primary)
        }
        .padding(.leading, 4)
    }
}

// MARK: - Settings Model Card

struct SettingsModelCard: View {
    let model: ModelLoader.ModelInfo
    let isDownloaded: Bool
    let isLoaded: Bool
    let isRecommended: Bool
    let isTooHeavy: Bool
    let downloadProgress: Double?
    let loadingProgress: Double?
    let onDownload: () -> Void
    let onLoad: () -> Void
    let onDelete: () -> Void

    @State private var showingDeleteAlert = false
    @State private var showingSettings = false

    // Category-based colors
    private var categoryColors: [Color] {
        switch model.category {
        case .recommended: return [.orange.opacity(0.15), .yellow.opacity(0.15)]
        case .japanese: return [.red.opacity(0.15), .pink.opacity(0.15)]
        case .vision: return [.blue.opacity(0.15), .cyan.opacity(0.15)]
        case .efficient: return [.green.opacity(0.15), .mint.opacity(0.15)]
        case .others: return [.purple.opacity(0.15), .indigo.opacity(0.15)]
        }
    }

    private var categoryGradient: [Color] {
        switch model.category {
        case .recommended: return [.orange, .yellow]
        case .japanese: return [.red, .pink]
        case .vision: return [.blue, .cyan]
        case .efficient: return [.green, .mint]
        case .others: return [.purple, .indigo]
        }
    }

    private var categoryIcon: String {
        switch model.category {
        case .recommended: return "star.fill"
        case .japanese: return "character.ja"
        case .vision: return "camera.fill"
        case .efficient: return "bolt.fill"
        case .others: return "cube.fill"
        }
    }

    // Model logo image name (if available)
    private var modelLogo: String? {
        let name = model.name.lowercased()
        if name.contains("qwen") { return "qwen-logo" }
        if name.contains("llama") { return "meta-logo" }
        if name.contains("deepseek") { return "deepseek-logo" }
        if name.contains("gemma") { return "google-logo" }
        if name.contains("phi") { return "microsoft-logo" }
        if name.contains("smolvlm") || name.contains("smol") { return "huggingface-logo" }
        if name.contains("rakuten") { return "rakuten-logo" }
        if name.contains("swallow") || name.contains("tinyswallow") { return "tokyotech-logo" }
        if name.contains("stablelm") || name.contains("japanese-stablelm") { return "stability-logo" }
        if name.contains("lfm") || name.contains("liquid") { return "liquid-logo" }
        return nil
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                // Model icon - logo or category icon
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(.linearGradient(
                            colors: categoryColors,
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ))
                        .frame(width: 44, height: 44)

                    if let logo = modelLogo, let uiImage = UIImage(named: logo) {
                        Image(uiImage: uiImage)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 28, height: 28)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                    } else {
                        Image(systemName: categoryIcon)
                            .font(.system(size: 20))
                            .foregroundStyle(.linearGradient(
                                colors: categoryGradient,
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ))
                    }
                }

                // Model info - flexible layout for full model name
                VStack(alignment: .leading, spacing: 6) {
                    // Name row - allow wrapping for long model names
                    HStack(alignment: .top, spacing: 6) {
                        Text(model.name)
                            .font(.system(size: 15, weight: .semibold))
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)

                        // Status badge (only one shown)
                        if isLoaded {
                            StatusBadge(text: String(localized: "model.status.in.use"), color: .green)
                        } else if model.isMLX {
                            StatusBadge(text: String(localized: "model.status.on_demand"), color: .secondary)
                        } else if isDownloaded {
                            StatusBadge(text: String(localized: "model.downloaded"), color: .blue)
                        } else if isRecommended {
                            StatusBadge(text: String(localized: "model.status.recommended"), color: .orange)
                        }

                        Spacer(minLength: 0)
                    }

                    // Description
                    Text(LanguageManager.shared.isJapanese ? model.description : model.descriptionEn)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }

                Spacer(minLength: 8)

                // Action button - fixed width
                actionButton
            }

            // Progress indicators
            if let progress = downloadProgress {
                VStack(spacing: 4) {
                    ProgressView(value: progress)
                        .progressViewStyle(.linear)
                        .tint(.purple)

                    Text(String(format: NSLocalizedString("model.status.downloading", comment: ""), Int(progress * 100)))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }

            if let progress = loadingProgress, isDownloaded && !isLoaded {
                VStack(spacing: 4) {
                    ProgressView(value: progress)
                        .progressViewStyle(.linear)
                        .tint(.blue)

                    Text(String(format: NSLocalizedString("model.status.loading", comment: ""), Int(progress * 100)))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(Color(.secondarySystemBackground))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(isLoaded ? Color.green.opacity(0.3) : Color.clear, lineWidth: 2)
        )
        .alert(String(localized: "model.delete.confirm.title"), isPresented: $showingDeleteAlert) {
            Button(String(localized: "common.cancel"), role: .cancel) {}
            Button(String(localized: "common.delete"), role: .destructive) { onDelete() }
        } message: {
            Text(String(localized: "model.delete.confirm.message", defaultValue: "\(model.name) を削除しますか？再度使用するにはダウンロードが必要です。"))
        }
        .sheet(isPresented: $showingSettings) {
            ModelSettingsView(modelId: model.id, modelName: model.name)
        }
    }

    @ViewBuilder
    private var actionButton: some View {
        if downloadProgress != nil {
            ProgressView()
                .scaleEffect(0.8)
                .frame(width: 80)
        } else if isDownloaded {
            HStack(spacing: 6) {
                if !isLoaded {
                    Button(action: onLoad) {
                        Text(String(localized: "model.action.load"))
                            .font(.system(size: 13, weight: .semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(.linearGradient(
                                colors: [.purple, .blue],
                                startPoint: .leading,
                                endPoint: .trailing
                            ))
                            .foregroundStyle(.white)
                            .clipShape(Capsule())
                    }
                }

                Menu {
                    Button {
                        showingSettings = true
                    } label: {
                        Label(String(localized: "model.action.settings"), systemImage: "slider.horizontal.3")
                    }

                    Divider()

                    Button(role: .destructive) {
                        showingDeleteAlert = true
                    } label: {
                        Label(String(localized: "model.action.delete"), systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(.tertiary)
                }
            }
        } else {
            VStack(alignment: .trailing, spacing: 4) {
                Button(action: onDownload) {
                    HStack(spacing: 3) {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.system(size: 14))
                        Text(ModelLoader.formatSize(model.sizeBytes))
                    }
                    .font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Color(.tertiarySystemBackground))
                    .foregroundStyle(.primary)
                    .clipShape(Capsule())
                }
                .accessibilityIdentifier("downloadModel-\(model.id)")

                // Recommended device badge
                HStack(spacing: 2) {
                    Image(systemName: "iphone")
                        .font(.system(size: 9))
                    Text(model.recommendedDeviceName)
                }
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Status Badge

struct StatusBadge: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.system(size: 9, weight: .semibold))
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(color.opacity(0.15))
            .foregroundStyle(color)
            .clipShape(Capsule())
    }
}

// MARK: - About Rows

struct AboutRow: View {
    let title: String
    let value: String
    let icon: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 16))
                .foregroundStyle(.secondary)
                .frame(width: 28)

            Text(title)
                .font(.system(size: 15))

            Spacer()

            Text(value)
                .font(.system(size: 15))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }
}

struct AboutLinkRow: View {
    let title: String
    let icon: String
    let url: String

    var body: some View {
        Link(destination: URL(string: url)!) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 16))
                    .foregroundStyle(.secondary)
                    .frame(width: 28)

                Text(title)
                    .font(.system(size: 15))
                    .foregroundStyle(.primary)

                Spacer()

                Image(systemName: "arrow.up.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        }
    }
}

// MARK: - System Prompt Editor View

struct SystemPromptEditorView: View {
    @Binding var customPrompt: String
    @Environment(\.dismiss) private var dismiss
    @State private var editingPrompt: String = ""
    @State private var showingResetAlert = false

    private var isJapanese: Bool {
        Locale.current.language.languageCode?.identifier == "ja"
    }

    private var defaultPromptPreview: String {
        if isJapanese {
            return """
            # 絶対ルール：知らないことは「知らない」と言う
            **これは最も重要なルールです。**
            - 知らないこと、自信がないことは絶対に推測や創作で答えない
            - 「分かりません」「知りません」と正直に言う
            - 嘘や作り話は絶対にしない
            """
        } else {
            return """
            # Absolute Rule: Say "I don't know" when you don't know
            **This is the most important rule.**
            - Never guess or make up answers
            - Say "I don't know" honestly
            - Never lie or fabricate
            """
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.chatBackgroundDynamic
                    .ignoresSafeArea()

                VStack(spacing: 16) {
                    // Instructions
                    Text(String(localized: "settings.prompt.editor.instruction"))
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 20)

                    // Text Editor
                    TextEditor(text: $editingPrompt)
                        .font(.system(size: 14, design: .monospaced))
                        .scrollContentBackground(.hidden)
                        .padding(12)
                        .background(
                            RoundedRectangle(cornerRadius: 12)
                                .fill(Color.cardBackground)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(Color.chatBorderDynamic, lineWidth: 1)
                        )
                        .padding(.horizontal, 20)

                    // Default prompt preview
                    VStack(alignment: .leading, spacing: 8) {
                        Text(String(localized: "settings.prompt.default.preview"))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.secondary)

                        Text(defaultPromptPreview)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.tertiary)
                            .lineLimit(6)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)

                    Spacer()
                }
                .padding(.top, 16)
            }
            .navigationTitle(String(localized: "settings.prompt.editor.title"))
            #if !targetEnvironment(macCatalyst)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "common.cancel")) {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button(String(localized: "common.save")) {
                        customPrompt = editingPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
                        dismiss()
                    }
                }
                ToolbarItem(placement: .bottomBar) {
                    Button(action: { showingResetAlert = true }) {
                        Label(String(localized: "settings.prompt.reset"), systemImage: "arrow.counterclockwise")
                    }
                    .disabled(editingPrompt.isEmpty)
                }
            }
            .alert(String(localized: "settings.prompt.reset.title"), isPresented: $showingResetAlert) {
                Button(String(localized: "settings.prompt.reset"), role: .destructive) {
                    editingPrompt = ""
                }
                Button(String(localized: "common.cancel"), role: .cancel) {}
            } message: {
                Text(String(localized: "settings.prompt.reset.message"))
            }
        }
        .onAppear {
            editingPrompt = customPrompt
        }
    }
}

#Preview {
    SettingsView()
        .environmentObject(AppState())
        .environmentObject(ThemeManager())
        .environmentObject(SyncManager())
}
