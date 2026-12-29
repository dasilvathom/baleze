import Foundation
import Security

/// Une clé, gardée dans le trousseau de cet iPhone et nulle part ailleurs.
struct Secret {
    let service: String
    let account: String

    private var query: [CFString: Any] { [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account] }

    func read() -> String? {
        var q = query
        q[kSecReturnData] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func save(_ key: String) -> Bool {
        delete()
        var q = query
        q[kSecValueData] = Data(key.utf8)
        q[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }

    func delete() { SecItemDelete(query as CFDictionary) }
}

/// Clé API Hevy.
enum HevyKey {
    private static let item = Secret(service: "Hevy", account: "cle-api")
    static func read() -> String? { item.read() }
    static func save(_ key: String) -> Bool { item.save(key) }
    static func delete() { item.delete() }
}
