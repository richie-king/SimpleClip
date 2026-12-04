import CryptoKit
import Foundation
import Security

enum KeychainKeyStore {
    private static let baseQuery: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "com.local.ClipTiny.encryption",
        kSecAttrAccount as String: "history-key-v1"
    ]

    static func loadOrCreateKey() throws -> SymmetricKey {
        var lookup = baseQuery
        lookup[kSecReturnData as String] = true
        lookup[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(lookup as CFDictionary, &result)
        if status == errSecSuccess, let data = result as? Data, data.count == 32 {
            return SymmetricKey(data: data)
        }
        guard status == errSecItemNotFound else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
        let key = SymmetricKey(size: .bits256)
        var insert = baseQuery
        insert[kSecAttrLabel as String] = "ClipTiny 历史加密密钥"
        insert[kSecValueData as String] = key.withUnsafeBytes { Data($0) }
        let addStatus = SecItemAdd(insert as CFDictionary, nil)
        guard addStatus == errSecSuccess else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(addStatus))
        }
        return key
    }
}
