import Foundation
import Security

/// Thin seam over the four `SecItem*` calls `KeychainTokenStore` needs (round-2 item 6:
/// `KeychainTokenStoreTests` must never touch the real Keychain). `SecItemStore` below is the
/// only production implementation; `AuthTests`' Mac-only `FakeSecureItemStore` is an in-memory
/// stand-in that can also simulate a failed save.
protocol SecureItemStore {
    func copyMatching(_ query: [String: Any]) -> (status: OSStatus, data: Data?)
    func add(_ attributes: [String: Any]) -> OSStatus
    func update(_ query: [String: Any], attributesToUpdate: [String: Any]) -> OSStatus
    func delete(_ query: [String: Any]) -> OSStatus
}

/// `SecItemCopyMatching`/`SecItemAdd`/`SecItemUpdate`/`SecItemDelete` verbatim.
struct SecItemStore: SecureItemStore {
    func copyMatching(_ query: [String: Any]) -> (status: OSStatus, data: Data?) {
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        return (status, result as? Data)
    }

    func add(_ attributes: [String: Any]) -> OSStatus {
        SecItemAdd(attributes as CFDictionary, nil)
    }

    func update(_ query: [String: Any], attributesToUpdate: [String: Any]) -> OSStatus {
        SecItemUpdate(query as CFDictionary, attributesToUpdate as CFDictionary)
    }

    func delete(_ query: [String: Any]) -> OSStatus {
        SecItemDelete(query as CFDictionary)
    }
}

/// `TokenStore` backed by the macOS Keychain (D8): one generic-password item, this device only
/// (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` — never synced via iCloud Keychain),
/// service derived from the bundle id so a second app (or a test run, which passes its own
/// `service`) never collides with it. CI and tests never touch the real Keychain (round-2 item
/// 6) — both `FakeTokenStore` (`AuthTests`) and `KeychainTokenStoreTests` itself now go through
/// an injected `SecureItemStore`, never `SecItemStore()`.
///
/// `FallibleTokenSave` (`SessionController.swift`) lets a save that silently failed — the real
/// `SecItemAdd`/`SecItemUpdate` can refuse (full Keychain, a permissions change, disk I/O) with
/// no way for the frozen `Core/Contract.TokenStore.save` (returns `Void`) to say so — surface as
/// a visible sentence instead of looking like sign-in quietly worked (round-2 item 6).
final class KeychainTokenStore: TokenStore, FallibleTokenSave {
    private let service: String
    private let account = "session"
    private let store: SecureItemStore
    private(set) var lastSaveFailed = false

    init(
        service: String = Bundle.main.bundleIdentifier ?? "com.collabcoders.AgentHuddle",
        store: SecureItemStore = SecItemStore()
    ) {
        self.service = service
        self.store = store
    }

    func load() -> StoredSession? {
        var query = baseQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        let (status, data) = store.copyMatching(query)
        guard status == errSecSuccess, let data else { return nil }
        return try? JSONDecoder().decode(StoredSession.self, from: data)
    }

    func save(_ session: StoredSession) {
        guard let data = try? JSONEncoder().encode(session) else {
            lastSaveFailed = true
            return
        }
        let query = baseQuery()
        let (existsStatus, _) = store.copyMatching(query)
        let status: OSStatus
        if existsStatus == errSecSuccess {
            status = store.update(query, attributesToUpdate: [kSecValueData as String: data])
        } else {
            var insert = query
            insert[kSecValueData as String] = data
            insert[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            status = store.add(insert)
        }
        lastSaveFailed = status != errSecSuccess
    }

    func clear() {
        _ = store.delete(baseQuery())
    }

    private func baseQuery() -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }
}
