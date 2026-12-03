import XCTest
@testable import LocalAIAgent

/// Tests for the chat-workspace model switcher logic.
/// These exercise the PRODUCTION pure consent helper (CloudAIConsent, defined
/// in CloudAIConsentView.swift) plus the pure provider→key mapping used by
/// ModelSwitcherView. No network access, no UI instantiation, no keychain.
///
/// Every test runs against its own unique UserDefaults suite so nothing here
/// can destructively edit UserDefaults.standard or leak state between tests.
final class ChatWorkspaceSwitcherTests: XCTestCase {

    /// A unique UserDefaults suite per test instance; removed after the test.
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUpWithError() throws {
        try super.setUpWithError()
        let name = "ChatWorkspaceSwitcherTests.\(self.name).\(UUID().uuidString)"
        guard let suite = UserDefaults(suiteName: name) else {
            throw XCTSkip("Could not create isolated UserDefaults suite \(name)")
        }
        suite.removePersistentDomain(forName: name)
        suiteName = name
        defaults = suite
    }

    override func tearDown() {
        if let suiteName = suiteName {
            defaults?.removePersistentDomain(forName: suiteName)
        }
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    // MARK: - Provider configuration gating

    func testProviderNamesIdentifyServicesWithoutStaleModelClaims() {
        XCTAssertEqual(CloudProvider.openai.displayName, "OpenAI")
        XCTAssertEqual(CloudProvider.anthropic.displayName, "Anthropic")
        XCTAssertEqual(CloudProvider.google.displayName, "Google")
        XCTAssertEqual(CloudProvider.openrouter.displayName, "OpenRouter")
        XCTAssertEqual(CloudProvider.teai.displayName, "teai.io")
    }

    /// Every CloudProvider must map to a distinct APIKeyProvider so the
    /// switcher can check KeychainManager.hasAPIKey(for:) per provider.
    func testCloudProviderKeyMappingIsOneToOne() {
        let providers = CloudProvider.allCases
        let keyProviders = providers.map { $0.apiKeyProvider }
        XCTAssertEqual(Set(providers).count, Set(keyProviders).count,
                       "Each CloudProvider must have a distinct APIKeyProvider")
    }

    // MARK: - Consent scoping (production CloudAIConsent helper)

    /// chatweb consent keeps the legacy shared key so existing
    /// ChatView/Settings callers are unaffected.
    func testChatwebConsentUsesLegacySharedKey() {
        XCTAssertEqual(CloudAIConsent.storageKey(for: .chatweb), "cloudAIConsentGiven",
                       "chatweb consent must keep the legacy key for existing callers")
    }

    /// External provider consent must be namespaced per provider and must
    /// never collide with the shared chatweb key.
    func testExternalConsentKeysAreNamespacedPerProvider() {
        var keys = Set<String>()
        for provider in CloudProvider.allCases {
            let key = CloudAIConsent.storageKey(for: .external(provider))
            XCTAssertTrue(key.hasPrefix("cloud_provider_consent."),
                          "External consent key must be namespaced: \(key)")
            XCTAssertNotEqual(key, CloudAIConsent.storageKey(for: .chatweb),
                              "External consent key must not reuse the chatweb key")
            XCTAssertTrue(keys.insert(key).inserted,
                          "External consent keys must be unique per provider (duplicate: \(key))")
        }
    }

    /// Default state: every scope requires a consent prompt.
    func testConsentPromptRequiredByDefault() {
        XCTAssertTrue(CloudAIConsent.requiresConsentPrompt(for: .chatweb, defaults: defaults))
        for provider in CloudProvider.allCases {
            XCTAssertTrue(CloudAIConsent.requiresConsentPrompt(for: .external(provider), defaults: defaults),
                          "\(provider) must require consent by default")
        }
    }

    /// Granting chatweb consent must NOT authorize any external provider —
    /// the core regression guard for the shared-consent bug.
    func testChatwebConsentDoesNotAuthorizeExternalProviders() {
        CloudAIConsent.grantConsent(for: .chatweb, defaults: defaults)
        XCTAssertFalse(CloudAIConsent.requiresConsentPrompt(for: .chatweb, defaults: defaults))
        for provider in CloudProvider.allCases {
            XCTAssertTrue(CloudAIConsent.requiresConsentPrompt(for: .external(provider), defaults: defaults),
                          "chatweb consent must not authorize \(provider)")
        }
    }

    /// Granting one external provider's consent must not authorize any other
    /// provider, nor chatweb.
    func testExternalConsentIsScopedToSingleProvider() {
        guard let first = CloudProvider.allCases.first else {
            XCTFail("CloudProvider.allCases must not be empty")
            return
        }
        CloudAIConsent.grantConsent(for: .external(first), defaults: defaults)
        XCTAssertFalse(CloudAIConsent.requiresConsentPrompt(for: .external(first), defaults: defaults))
        XCTAssertTrue(CloudAIConsent.requiresConsentPrompt(for: .chatweb, defaults: defaults),
                      "External consent must not authorize chatweb")
        for provider in CloudProvider.allCases where provider != first {
            XCTAssertTrue(CloudAIConsent.requiresConsentPrompt(for: .external(provider), defaults: defaults),
                          "Consent for \(first) must not authorize \(provider)")
        }
    }

    /// Granting external consent must never write the chatweb-only
    /// chatwebModeEnabled flag (the switcher's external path uses
    /// CloudAIConsent.grantConsent only).
    func testExternalConsentGrantDoesNotTouchChatwebModeEnabled() {
        for provider in CloudProvider.allCases {
            CloudAIConsent.grantConsent(for: .external(provider), defaults: defaults)
        }
        XCTAssertFalse(defaults.bool(forKey: "chatwebModeEnabled"),
                       "External consent path must not write chatwebModeEnabled")
        XCTAssertFalse(defaults.bool(forKey: "cloudAIConsentGiven"),
                       "External consent path must not write the shared chatweb consent")
    }

    /// Consent state round-trips through the injected UserDefaults.
    func testConsentRoundTripViaUserDefaults() {
        for provider in CloudProvider.allCases {
            let scope = CloudAIConsent.Scope.external(provider)
            XCTAssertFalse(CloudAIConsent.hasConsent(for: scope, defaults: defaults))
            CloudAIConsent.grantConsent(for: scope, defaults: defaults)
            XCTAssertTrue(CloudAIConsent.hasConsent(for: scope, defaults: defaults))
        }
    }
}
