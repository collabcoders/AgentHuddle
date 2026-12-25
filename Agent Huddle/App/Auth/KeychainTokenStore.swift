import Foundation

/// `TokenStore` backed by the macOS Keychain (D8). Stub bodies: the auth lane adds the real
/// `SecItemAdd`/`SecItemCopyMatching`/`SecItemDelete` calls; this pins the type `UI/Settings`
/// and `SessionController` construct against. Round 2: stores one `StoredSession`
/// (access/refresh token, expiry, provider, user_id, login_id) rather than a three-value tuple.
final class KeychainTokenStore: TokenStore {
    func load() -> StoredSession? {
        nil
    }

    func save(_ session: StoredSession) {
        // no-op stub
    }

    func clear() {
        // no-op stub
    }
}
