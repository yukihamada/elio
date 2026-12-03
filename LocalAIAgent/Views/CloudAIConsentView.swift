import SwiftUI

/// Pure, UI-free consent decision logic for cloud AI features.
///
/// Two independent consent scopes exist:
/// - chatweb.ai (first-party cloud): persisted as `cloudAIConsentGiven`.
/// - External API providers (genius mode): persisted per provider as
///   `cloud_provider_consent.<provider.rawValue>`.
///
/// The shared chatweb consent must NEVER authorize an external provider —
/// each external provider requires its own explicit consent.
enum CloudAIConsent {

    /// The cloud feature a consent decision applies to.
    enum Scope: Equatable {
        /// First-party chatweb.ai cloud mode.
        case chatweb
        /// External API provider used by genius mode.
        case external(CloudProvider)
    }

    /// UserDefaults key for a scope. chatweb keeps the legacy shared key so
    /// existing ChatView/Settings callers are unaffected; external providers
    /// are namespaced per provider.
    static func storageKey(for scope: Scope) -> String {
        switch scope {
        case .chatweb:
            return "cloudAIConsentGiven"
        case .external(let provider):
            return "cloud_provider_consent.\(provider.rawValue)"
        }
    }

    /// Whether consent has been given for the scope.
    static func hasConsent(for scope: Scope,
                           defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: storageKey(for: scope))
    }

    /// Records consent for the scope. Never touches the chatweb-only
    /// `chatwebModeEnabled` flag — that write stays with the chatweb callers.
    static func grantConsent(for scope: Scope,
                             defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: storageKey(for: scope))
    }

    /// Whether activating the scope must be gated behind a consent prompt.
    static func requiresConsentPrompt(for scope: Scope,
                                      defaults: UserDefaults = .standard) -> Bool {
        !hasConsent(for: scope, defaults: defaults)
    }
}

struct CloudAIConsentView: View {
    let onAgree: () -> Void
    let onCancel: () -> Void
    /// The cloud target this consent covers. Defaults to `.chatweb` so
    /// existing ChatView/Settings callers keep the original chatweb copy.
    var scope: CloudAIConsent.Scope = .chatweb

    /// Provider being consented to, when scope is external.
    private var externalProvider: CloudProvider? {
        if case .external(let provider) = scope { return provider }
        return nil
    }

    /// Display name of the consent target (actual provider for external).
    private var targetName: String {
        // The historical OpenAI display alias is "Cloud AI"; consent must
        // name the actual recipient rather than that generic label.
        if externalProvider == .openai { return "OpenAI" }
        return externalProvider?.displayName ?? "chatweb.ai"
    }

    var body: some View {
        VStack(spacing: 0) {
            // Handle
            RoundedRectangle(cornerRadius: 2)
                .fill(Color(UIColor.tertiaryLabel))
                .frame(width: 36, height: 4)
                .padding(.top, 12)

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // Header
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 12) {
                            Image(systemName: externalProvider?.icon ?? "cloud.fill")
                                .font(.system(size: 28))
                                .foregroundStyle(externalProvider == nil ? .indigo : .purple)
                            Text(externalProvider == nil
                                 ? String(localized: "consent.title", defaultValue: "クラウドAIの利用について")
                                 : String(format: String(localized: "cloud_provider_consent.title", defaultValue: "%@ の利用について"), targetName))
                                .font(.system(size: 20, weight: .bold))
                        }

                        Text(String(localized: "consent.subtitle", defaultValue: "有効にする前に以下の内容をご確認ください"))
                            .font(.system(size: 14))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 8)

                    // Data disclosure section
                    VStack(alignment: .leading, spacing: 12) {
                        Text(String(localized: "consent.dataSection", defaultValue: "送信されるデータ"))
                            .font(.system(size: 15, weight: .semibold))

                        consentRow(
                            icon: "bubble.left.and.bubble.right.fill",
                            color: externalProvider == nil ? .indigo : .purple,
                            title: String(localized: "consent.messages", defaultValue: "会話メッセージ"),
                            detail: externalProvider == nil
                                ? String(localized: "consent.messages.detail", defaultValue: "入力したメッセージと会話履歴がchatweb.aiのサーバーに送信されます")
                                : String(format: String(localized: "cloud_provider_consent.messages.detail", defaultValue: "入力したメッセージと会話履歴が %@ のサーバーに送信されます"), targetName)
                        )
                        consentRow(
                            icon: "lock.shield.fill",
                            color: .green,
                            title: String(localized: "consent.encryption", defaultValue: "通信の暗号化"),
                            detail: String(localized: "consent.encryption.detail", defaultValue: "すべての通信はTLS/HTTPSで暗号化されます")
                        )
                        if externalProvider != nil {
                            consentRow(
                                icon: "key.fill",
                                color: .blue,
                                title: String(localized: "cloud_provider_consent.apikey.title", defaultValue: "あなたのAPIキー"),
                                detail: String(format: String(localized: "cloud_provider_consent.apikey.detail", defaultValue: "設定で登録した %@ のAPIキーがリクエスト認証に使われます"), targetName)
                            )
                            consentRow(
                                icon: "yensign.circle.fill",
                                color: .orange,
                                title: String(localized: "cloud_provider_consent.cost.title", defaultValue: "料金"),
                                detail: String(format: String(localized: "cloud_provider_consent.cost.detail", defaultValue: "利用分は %@ との契約に基づき課金されます。料金はプロバイダが定めます"), targetName)
                            )
                        }
                    }
                    .padding(16)
                    .background(Color(.secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 12))

                    // Note
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "info.circle.fill")
                            .foregroundStyle(.secondary)
                            .font(.system(size: 14))
                        Text(externalProvider == nil
                             ? String(localized: "consent.note", defaultValue: "クラウドAIを無効にすると、すべての処理がデバイス上で行われ、データは外部に送信されません。設定からいつでも切り替えられます。")
                             : String(format: String(localized: "cloud_provider_consent.note", defaultValue: "%@ は外部サービスです。データの取り扱いはプロバイダのプライバシーポリシーに従います。モデル切り替えからいつでもローカルAIに戻れます。"), targetName))
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }

                    if externalProvider == nil {
                        Link(destination: URL(string: "https://chatweb.ai/privacy")!) {
                            Label(
                                String(localized: "consent.privacyPolicy", defaultValue: "プライバシーポリシーを確認する"),
                                systemImage: "arrow.up.right.square"
                            )
                            .font(.system(size: 14))
                            .foregroundStyle(.indigo)
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
            }

            // Buttons
            VStack(spacing: 10) {
                Button(action: onAgree) {
                    Text(externalProvider == nil
                         ? String(localized: "consent.agree", defaultValue: "同意してクラウドAIを有効にする")
                         : String(format: String(localized: "cloud_provider_consent.agree", defaultValue: "同意して %@ を有効にする"), targetName))
                        .font(.system(size: 16, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .background(
                            LinearGradient(
                                colors: externalProvider == nil ? [.indigo, .blue] : [.purple, .indigo],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                }

                Button(action: onCancel) {
                    Text(externalProvider == nil
                         ? String(localized: "consent.cancel", defaultValue: "キャンセル（ローカルAIを維持）")
                         : String(localized: "cloud_provider_consent.cancel", defaultValue: "キャンセル（現在のモードを維持）"))
                        .font(.system(size: 15, weight: .medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 30)
        }
        .background(Color(UIColor.systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func consentRow(icon: String, color: Color, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 16))
                .foregroundStyle(color)
                .frame(width: 24)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 14, weight: .medium))
                Text(detail)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        }
    }
}
