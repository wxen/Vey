import Foundation
import Security

enum Vault {
    private static func query(_ name: String) -> [String: Any] {
        var q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "Vey") + ".services",
            kSecAttrAccount as String: name,
            kSecAttrSynchronizable as String: false,
        ]
        #if os(macOS)
            q[kSecUseDataProtectionKeychain as String] = true
        #endif
        return q
    }
    private static func fault(_ status: OSStatus) -> VeyFault {
        status == errSecMissingEntitlement ? .native("keychain_signature") : .keychain
    }
    static func read(_ name: String) throws -> String {
        var q = query(name)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var ref: CFTypeRef?
        let result = SecItemCopyMatching(q as CFDictionary, &ref)
        guard result == errSecSuccess, let data = ref as? Data, let secret = String(data: data, encoding: .utf8),
            !secret.isEmpty
        else {
            throw result == errSecItemNotFound ? NetworkFault.missingKey : fault(result)
        }
        return secret
    }
    @discardableResult static func write(_ secret: String, as name: String = uuid()) throws -> String {
        guard !secret.isEmpty, secret.utf8.count < 16384, !secret.contains("\n"), !secret.contains("\r") else {
            throw VeyFault.config
        }
        var q = query(name)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        q[kSecValueData as String] = Data(secret.utf8)
        let result = SecItemAdd(q as CFDictionary, nil)
        if result == errSecDuplicateItem {
            let status = SecItemUpdate(
                query(name) as CFDictionary, [kSecValueData as String: Data(secret.utf8)] as CFDictionary)
            guard status == errSecSuccess else { throw fault(status) }
        } else if result != errSecSuccess {
            throw fault(result)
        }
        return name
    }
    static func remove(_ name: String) throws {
        let result = SecItemDelete(query(name) as CFDictionary)
        if result != errSecSuccess && result != errSecItemNotFound { throw fault(result) }
    }
}
