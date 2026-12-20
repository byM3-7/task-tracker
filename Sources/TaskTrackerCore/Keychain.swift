import Foundation
import Security

/// Secrets (OAuth client + refresh token) live only in the macOS Keychain, never in the project folder.
public enum Keychain {
    public static let service = "local.tasktracker.google"
    public static let clientAccount = "client"
    public static let refreshAccount = "refresh"

    private static func base(_ account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    public static func read(_ account: String) -> Data? {
        var q = base(account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess else { return nil }
        return out as? Data
    }

    public static func write(_ data: Data, account: String) throws {
        let q = base(account)
        let status = SecItemUpdate(q as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var add = q
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            let s = SecItemAdd(add as CFDictionary, nil)
            guard s == errSecSuccess else { throw TTError.io("Keychain error \(s)") }
        } else if status != errSecSuccess {
            throw TTError.io("Keychain error \(status)")
        }
    }

    public static func delete(_ account: String) {
        SecItemDelete(base(account) as CFDictionary)
    }
}
