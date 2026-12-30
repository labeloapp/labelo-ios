import Foundation
import Security

/// Small secrets that stay in this iPhone's keychain: a chip's keys and a web address's password.
enum KeyStore {
    static func save(_ data: Data, as name: String) throws {
        let item = query(name)
        SecItemDelete(item as CFDictionary)
        var new = item
        new[kSecValueData] = data
        new[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlocked
        guard SecItemAdd(new as CFDictionary, nil) == errSecSuccess else {
            throw NFCProblem.other(title: "The key couldn’t be saved", advice: "Nothing on the tag was changed. Unlock your iPhone and try again.")
        }
    }

    static func load(_ name: String) -> Data? {
        var item = query(name), found: CFTypeRef?
        item[kSecReturnData] = true
        guard SecItemCopyMatching(item as CFDictionary, &found) == errSecSuccess else { return nil }
        return found as? Data
    }

    static func delete(_ name: String) { SecItemDelete(query(name) as CFDictionary) }

    private static func query(_ name: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "app.labelo.keys", kSecAttrAccount: name]
    }
}
