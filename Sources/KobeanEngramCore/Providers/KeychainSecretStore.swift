import Foundation
import Security

public enum SecretSource: String, Sendable, Equatable {
    case keychain = "Keychain"
    case environment = "Environment"
    case none = "Not Set"
}

/// Stores provider API keys securely in the macOS Login Keychain,
/// with automatic read fallback to standard environment variables (`OPENAI_API_KEY`, etc.).
public final class KeychainSecretStore: @unchecked Sendable {
    public static let shared = KeychainSecretStore()
    private let service: String

    public init(service: String = "com.kobenguyent.KobeanEngram.providers") {
        self.service = service
    }

    public func saveAPIKey(_ apiKey: String, forProviderID providerID: String) throws {
        let trimmed = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            deleteAPIKey(forProviderID: providerID)
            return
        }
        guard let data = trimmed.data(using: .utf8) else { return }

        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: providerID
        ]

        // Delete existing item first to avoid duplicate status errors
        SecItemDelete(baseQuery as CFDictionary)

        var addQuery = baseQuery
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock

        let status = SecItemAdd(addQuery as CFDictionary, nil)
        if status != errSecSuccess {
            throw NSError(
                domain: NSOSStatusErrorDomain,
                code: Int(status),
                userInfo: [NSLocalizedDescriptionKey: "Keychain save failed (OSStatus \(status))"]
            )
        }
    }

    public func loadKeychainKey(forProviderID providerID: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: providerID,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess,
              let data = item as? Data,
              let str = String(data: data, encoding: .utf8),
              !str.isEmpty else {
            return nil
        }
        return str
    }

    public func deleteAPIKey(forProviderID providerID: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: providerID
        ]
        SecItemDelete(query as CFDictionary)
    }

    /// Resolves the active API key for a provider: Keychain takes precedence over environment variables.
    public func resolveAPIKey(
        for provider: AIProviderConfig,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> (key: String?, source: SecretSource) {
        if let stored = loadKeychainKey(forProviderID: provider.id), !stored.isEmpty {
            return (stored, .keychain)
        }
        for envName in provider.kind.environmentVariableNames {
            if let val = environment[envName]?.trimmingCharacters(in: .whitespacesAndNewlines),
               !val.isEmpty {
                return (val, .environment)
            }
        }
        return (nil, .none)
    }
}
