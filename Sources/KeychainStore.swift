import Foundation
import Security

enum KeychainError: LocalizedError {
    case status(OSStatus)

    var errorDescription: String? {
        switch self {
        case .status(let status):
            if let message = SecCopyErrorMessageString(status, nil) as String? {
                return "钥匙串操作失败：\(message)"
            }
            return "钥匙串操作失败（\(status)）"
        }
    }
}

struct KeychainStore {
    static func account(for system: SAPSystem) -> String {
        system.user.isEmpty ? "default" : system.user
    }

    private static func baseQuery(for system: SAPSystem) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: system.credentialKey,
            kSecAttrAccount as String: account(for: system)
        ]
    }

    static func hasPassword(for system: SAPSystem) -> Bool {
        var query = baseQuery(for: system)
        query[kSecReturnData as String] = false
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        return SecItemCopyMatching(query as CFDictionary, nil) == errSecSuccess
    }

    static func password(for system: SAPSystem) -> String? {
        var query = baseQuery(for: system)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func save(password: String, for system: SAPSystem) throws {
        let data = Data(password.utf8)
        let query = baseQuery(for: system)
        let attributes: [String: Any] = [kSecValueData as String: data]
        var status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)

        if status == errSecItemNotFound {
            var addQuery = query
            addQuery[kSecValueData as String] = data
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
            status = SecItemAdd(addQuery as CFDictionary, nil)
        }

        guard status == errSecSuccess else { throw KeychainError.status(status) }
    }

    static func deletePassword(for system: SAPSystem) {
        SecItemDelete(baseQuery(for: system) as CFDictionary)
    }
}
