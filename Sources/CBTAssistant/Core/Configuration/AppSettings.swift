import Foundation

/// Persistent user settings for CBT Assistant.
public struct AppSettings: Codable, Equatable, Sendable {
    public var activeProvider: AIProviderKind
    public var providerModels: [String: String]
    public var autoDismissDelay: Double
    public var isHistoryEnabled: Bool
    public var isInMemoryOnlyCapture: Bool
    public var isAccessibilityEnabled: Bool
    public var retentionDays: Int
    public var shortcutConfiguration: ShortcutConfiguration
    public var answerKeyShortcutConfiguration: ShortcutConfiguration
    public var captureMode: CaptureMode
    public var captureRegion: CaptureRegion?

    public static let `default` = AppSettings(
        activeProvider: .mock,
        providerModels: [
            AIProviderKind.mock.rawValue: "mock-analyzer-v1",
            AIProviderKind.openai.rawValue: "gpt-4o-mini",
            AIProviderKind.gemini.rawValue: "gemini-1.5-flash",
            AIProviderKind.claude.rawValue: "claude-3-5-haiku"
        ],
        autoDismissDelay: 12.0,
        isHistoryEnabled: true,
        isInMemoryOnlyCapture: true,
        isAccessibilityEnabled: false,
        retentionDays: 30,
        shortcutConfiguration: .default,
        answerKeyShortcutConfiguration: .defaultAnswerKey,
        captureMode: .fullDisplay,
        captureRegion: nil
    )

    public init(
        activeProvider: AIProviderKind = .mock,
        providerModels: [String: String] = [:],
        autoDismissDelay: Double = 12.0,
        isHistoryEnabled: Bool = true,
        isInMemoryOnlyCapture: Bool = true,
        isAccessibilityEnabled: Bool = false,
        retentionDays: Int = 30,
        shortcutConfiguration: ShortcutConfiguration = .default,
        answerKeyShortcutConfiguration: ShortcutConfiguration = .defaultAnswerKey,
        captureMode: CaptureMode = .fullDisplay,
        captureRegion: CaptureRegion? = nil
    ) {
        self.activeProvider = activeProvider
        self.providerModels = providerModels.isEmpty ? AppSettings.default.providerModels : providerModels
        self.autoDismissDelay = autoDismissDelay
        self.isHistoryEnabled = isHistoryEnabled
        self.isInMemoryOnlyCapture = isInMemoryOnlyCapture
        self.isAccessibilityEnabled = isAccessibilityEnabled
        self.retentionDays = retentionDays
        self.shortcutConfiguration = shortcutConfiguration
        self.answerKeyShortcutConfiguration = answerKeyShortcutConfiguration
        self.captureMode = captureMode
        self.captureRegion = captureRegion
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let def = AppSettings.default
        self.activeProvider = try container.decodeIfPresent(AIProviderKind.self, forKey: .activeProvider) ?? def.activeProvider
        self.providerModels = try container.decodeIfPresent([String: String].self, forKey: .providerModels) ?? def.providerModels
        self.autoDismissDelay = try container.decodeIfPresent(Double.self, forKey: .autoDismissDelay) ?? def.autoDismissDelay
        self.isHistoryEnabled = try container.decodeIfPresent(Bool.self, forKey: .isHistoryEnabled) ?? def.isHistoryEnabled
        self.isInMemoryOnlyCapture = try container.decodeIfPresent(Bool.self, forKey: .isInMemoryOnlyCapture) ?? def.isInMemoryOnlyCapture
        self.isAccessibilityEnabled = try container.decodeIfPresent(Bool.self, forKey: .isAccessibilityEnabled) ?? def.isAccessibilityEnabled
        self.retentionDays = try container.decodeIfPresent(Int.self, forKey: .retentionDays) ?? def.retentionDays
        self.shortcutConfiguration = try container.decodeIfPresent(ShortcutConfiguration.self, forKey: .shortcutConfiguration) ?? def.shortcutConfiguration
        self.answerKeyShortcutConfiguration = try container.decodeIfPresent(ShortcutConfiguration.self, forKey: .answerKeyShortcutConfiguration) ?? def.answerKeyShortcutConfiguration
        self.captureMode = try container.decodeIfPresent(CaptureMode.self, forKey: .captureMode) ?? def.captureMode
        self.captureRegion = try container.decodeIfPresent(CaptureRegion.self, forKey: .captureRegion)
    }

    /// Returns configured model name for a given provider, or default if unset.
    public func model(for provider: AIProviderKind) -> String {
        return providerModels[provider.rawValue] ?? AppSettings.default.providerModels[provider.rawValue] ?? "default"
    }
}

/// Service managing persistence and synchronization of AppSettings via UserDefaults.
public final class SettingsStore: ObservableObject, @unchecked Sendable {
    public static let shared = SettingsStore()

    private let userDefaults: UserDefaults
    private let key: String
    private let lock = NSLock()

    @Published public private(set) var settings: AppSettings

    public init(
        userDefaults: UserDefaults = .standard,
        key: String = "com.cbtassistant.settings"
    ) {
        self.userDefaults = userDefaults
        self.key = key

        if let data = userDefaults.data(forKey: key),
           let loaded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            self.settings = loaded
        } else {
            self.settings = .default
        }
    }

    /// Updates current settings and writes changes to storage.
    public func update(_ transform: (inout AppSettings) -> Void) {
        lock.lock()
        defer { lock.unlock() }

        var current = settings
        transform(&current)
        self.settings = current

        if let encoded = try? JSONEncoder().encode(current) {
            userDefaults.set(encoded, forKey: key)
        }
    }

    /// Resets all settings to factory default.
    public func resetToDefaults() {
        lock.lock()
        defer { lock.unlock() }

        self.settings = .default
        if let encoded = try? JSONEncoder().encode(AppSettings.default) {
            userDefaults.set(encoded, forKey: key)
        }
    }
}
