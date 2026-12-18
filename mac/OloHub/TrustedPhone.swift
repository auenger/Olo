import Foundation
import Security

// The login keychain survives app updates. Development and Release have distinct services.
enum TrustedPhone {
    #if SMOKE
    private static var saved: Data?
    static func save(_ value: Data?) -> Bool { saved = value; return true }
    static func load() -> Data? { saved }
    #else
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: (Bundle.main.bundleIdentifier ?? HubBuild.name) + ".reconnect",
         kSecAttrAccount as String: "phone.v1"]
    }

    static func load() -> Data? {
        var q = query
        q[kSecReturnData as String] = true
        var value: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &value) == errSecSuccess,
              let data = value as? Data, data.count == 32 else { return nil }
        return data
    }

    static func save(_ value: Data?) -> Bool {
        guard let value else {
            let result = SecItemDelete(query as CFDictionary)
            return result == errSecSuccess || result == errSecItemNotFound
        }
        let fields = [kSecValueData as String: value]
        let result = SecItemUpdate(query as CFDictionary, fields as CFDictionary)
        if result != errSecItemNotFound { return result == errSecSuccess }
        return SecItemAdd(query.merging(fields) { _, new in new } as CFDictionary, nil) == errSecSuccess
    }
    #endif
}
