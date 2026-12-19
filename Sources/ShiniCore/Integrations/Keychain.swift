import Foundation
import Security

package final class OpenAIKeySession: @unchecked Sendable {
    private let lock = NSLock()
    private var cached: String?
    package init() {}

    package func read(_ load: () throws -> String?) rethrows -> String? {
        try lock.withLock {
            if let cached { return cached }
            let value = try load()
            if let value, !value.clean.isEmpty { cached = value }
            return value
        }
    }

    package func save(_ value: String, persist: () throws -> Void) rethrows {
        try lock.withLock {
            try persist()
            cached = value.clean.isEmpty ? nil : value.clean
        }
    }
}

package enum Keychain {
    private static let session = OpenAIKeySession()
    package static let openAI = "openai"
    private static func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.shinigamiyo.shini",
         kSecAttrAccount as String: account]
    }

    /// Only match the item. Never request password bytes to draw a status.
    package static func hasOpenAIKey() -> Bool {
        SecItemCopyMatching(query(openAI) as CFDictionary, nil) == errSecSuccess
    }

    package static func put(_ secret: String, for account: String) throws {
        if account == openAI {
            return try session.save(secret) { try store(secret, for: account) }
        }
        try store(secret, for: account)
    }

    private static func store(_ secret: String, for account: String) throws {
        let find = query(account)
        if secret.clean.isEmpty {
            let code = SecItemDelete(find as CFDictionary)
            guard code == errSecSuccess || code == errSecItemNotFound else { throw error(code) }
            return
        }
        let attrs = [kSecValueData as String: Data(secret.clean.utf8)]
        var code = SecItemUpdate(find as CFDictionary, attrs as CFDictionary)
        if code == errSecItemNotFound {
            var item = find.merging(attrs) { _, new in new }
            item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            code = SecItemAdd(item as CFDictionary, nil)
        }
        guard code == errSecSuccess else { throw error(code) }
    }

    package static func get(_ account: String) throws -> String? {
        if account == openAI { return try session.read { try load(account) } }
        return try load(account)
    }

    private static func load(_ account: String) throws -> String? {
        var find = query(account)
        find[kSecReturnData as String] = true
        find[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let code = SecItemCopyMatching(find as CFDictionary, &item)
        if code == errSecItemNotFound { return nil }
        guard code == errSecSuccess, let bytes = item as? Data else { throw error(code) }
        return String(data: bytes, encoding: .utf8)
    }

    private static func error(_ code: OSStatus) -> Problem {
        Problem("Связка ключей macOS недоступна (\(code)).")
    }
}
