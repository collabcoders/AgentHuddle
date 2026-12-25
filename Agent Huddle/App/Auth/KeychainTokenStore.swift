import Foundation
import Security

/// `TokenStore` backed by the macOS Keychain (D8): one generic-password item, this device only
/// (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` — never synced via iCloud Keychain),
/// service derived from the bundle id so a second app (or a test run, which passes its own
/// `service`) never collides with it. CI and tests never touch the real Keychain — they use an
/// in-memory `FakeTokenStore` (`AuthTests`), except `KeychainTokenStoreTests` itself, which uses
/// a throwaway per-run service name so it can never read or clobber Johnny's real session.
final class KeychainTokenStore: TokenStore {
    private let service: String
    private let account = "session"

    init(service: String = Bundle.main.bundleIdentifier ?? "com.collabcoders.AgentHuddle") {
        self.service = service
    }

    func load() -> StoredSession? {
        var query = baseQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(StoredSession.self, from: data)
    }

    func save(_ session: StoredSession) {
        guard let data = try? JSONEncoder().encode(session) else { return }
        let query = baseQuery()
        let status = SecItemCopyMatching(query as CFDictionary, nil)
        if status == errSecSuccess {
            SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        } else {
            var insert = query
            insert[kSecValueData as String] = data
            insert[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            SecItemAdd(insert as CFDictionary, nil)
        }
    }

    func clear() {
        SecItemDelete(baseQuery() as CFDictionary)
    }

    private func baseQuery() -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }
}
