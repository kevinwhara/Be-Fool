import Foundation
import Security

/// Protocol defining Keychain management operations for AI provider credentials.
public protocol KeychainManaging: Sendable {
    func saveKey(_ key: String, for provider: AIProviderKind) throws
    func getKey(for provider: AIProviderKind) -> String?
    func deleteKey(for provider: AIProviderKind) throws
    func hasKey(for provider: AIProviderKind) -> Bool
}

/// Native macOS Keychain service for storing API keys securely.
public final class KeychainManager: KeychainManaging, @unchecked Sendable {
    public static let shared = KeychainManager()

    public let serviceName: String

    public init(serviceName: String = "com.cbtassistant.apikeys") {
        self.serviceName = serviceName
    }

    private func accountName(for provider: AIProviderKind) -> String {
        return "\(provider.rawValue.lowercased())_api_key"
    }

    /// Saves or updates an API key in macOS Keychain.
    public func saveKey(_ key: String, for provider: AIProviderKind) throws {
        let account = accountName(for: provider)
        let data = Data(key.utf8)

        // Delete existing item first to avoid duplicate item errors
        _ = try? deleteKey(for: provider)

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: account,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]

        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else {
            CBTLogger.shared.error(
                CBTLogger.shared.storage,
                "Failed to save Keychain item for [\(provider.rawValue)], status: \(status)"
            )
            throw CBTError.keychainOperationFailed(status: status)
        }

        CBTLogger.shared.info(
            CBTLogger.shared.storage,
            "Successfully saved API key in Keychain for [\(provider.rawValue)]"
        )
    }

    /// Retrieves an API key from macOS Keychain.
    public func getKey(for provider: AIProviderKind) -> String? {
        let account = accountName(for: provider)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)

        guard status == errSecSuccess, let data = item as? Data, let key = String(data: data, encoding: .utf8) else {
            return nil
        }

        return key.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Deletes an API key from macOS Keychain.
    public func deleteKey(for provider: AIProviderKind) throws {
        let account = accountName(for: provider)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: account
        ]

        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            CBTLogger.shared.error(
                CBTLogger.shared.storage,
                "Failed to delete Keychain item for [\(provider.rawValue)], status: \(status)"
            )
            throw CBTError.keychainOperationFailed(status: status)
        }

        CBTLogger.shared.info(
            CBTLogger.shared.storage,
            "Deleted API key in Keychain for [\(provider.rawValue)]"
        )
    }

    /// Checks if a non-empty API key exists for the given provider.
    public func hasKey(for provider: AIProviderKind) -> Bool {
        guard let key = getKey(for: provider) else { return false }
        return !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

/// In-memory mock keychain manager for isolated unit tests.
public final class MockKeychainManager: KeychainManaging, @unchecked Sendable {
    private var storage: [AIProviderKind: String] = [:]
    private let lock = NSLock()

    public init(initialKeys: [AIProviderKind: String] = [:]) {
        self.storage = initialKeys
    }

    public func saveKey(_ key: String, for provider: AIProviderKind) throws {
        lock.lock()
        defer { lock.unlock() }
        storage[provider] = key
    }

    public func getKey(for provider: AIProviderKind) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return storage[provider]
    }

    public func deleteKey(for provider: AIProviderKind) throws {
        lock.lock()
        defer { lock.unlock() }
        storage.removeValue(forKey: provider)
    }

    public func hasKey(for provider: AIProviderKind) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return !(storage[provider]?.isEmpty ?? true)
    }
}
