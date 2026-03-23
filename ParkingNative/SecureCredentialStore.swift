import Foundation
import Security

/// Keychain 기반 자격증명 저장소
/// Android의 SecureCredentialStore (EncryptedSharedPreferences) 대응
enum SecureCredentialStore {
    private static let service = "com.inogard.parking"

    struct Credentials {
        let userId: String
        let password: String
        let autoLoginEnabled: Bool
    }

    static func save(userId: String, password: String, autoLogin: Bool) {
        let data: [String: Any] = [
            "userId": userId,
            "password": password,
            "autoLoginEnabled": autoLogin,
        ]
        guard let jsonData = try? JSONSerialization.data(withJSONObject: data) else { return }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "credentials",
        ]
        SecItemDelete(query as CFDictionary)

        var addQuery = query
        addQuery[kSecValueData as String] = jsonData
        SecItemAdd(addQuery as CFDictionary, nil)
    }

    static func load() -> Credentials? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "credentials",
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data,
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        return Credentials(
            userId: dict["userId"] as? String ?? "",
            password: dict["password"] as? String ?? "",
            autoLoginEnabled: dict["autoLoginEnabled"] as? Bool ?? false
        )
    }

    static func clearCredentials() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "credentials",
        ]
        SecItemDelete(query as CFDictionary)
    }

    static func hasCredentials() -> Bool {
        return load() != nil
    }

    static func isAutoLoginEnabled() -> Bool {
        return load()?.autoLoginEnabled ?? false
    }
}
