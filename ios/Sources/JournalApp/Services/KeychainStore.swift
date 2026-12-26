import Foundation
import Security

/// The password of the server, the passphrase of the backups, and the hash of the PIN. They stay on this phone.
public enum KeychainStore {
    private static let service = "com.ryangustafson.Journal.secrets"

    public enum Key: String {
        case webDavPassword = "webdav_password"
        case backupPassphrase = "backup_passphrase"
        case appPinHash = "app_pin_hash"
    }

    private static func query(_ key: Key) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key.rawValue,
        ]
    }

    public static func get(_ key: Key) -> String {
        var question = query(key)
        question[kSecReturnData as String] = true
        question[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(question as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }

    /// An empty text removes it. Returns false when it could not be stored; what was there before is kept then.
    @discardableResult
    public static func set(_ value: String, for key: Key) -> Bool {
        if value.isEmpty { return delete(key) }
        if value == get(key) { return true }
        let content: [String: Any] = [
            kSecValueData as String: Data(value.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let status = SecItemUpdate(query(key) as CFDictionary, content as CFDictionary)
        if status == errSecSuccess { return true }
        guard status == errSecItemNotFound else { return false }
        return SecItemAdd(query(key).merging(content) { $1 } as CFDictionary, nil) == errSecSuccess
    }

    @discardableResult
    public static func delete(_ key: Key) -> Bool {
        let status = SecItemDelete(query(key) as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}
