import Foundation

/// `TokenStore` backed by the macOS Keychain (D8). Stub bodies: the auth lane adds the real
/// `SecItemAdd`/`SecItemCopyMatching`/`SecItemDelete` calls; this pins the type `UI/Settings`
/// and the app delegate construct against.
final class KeychainTokenStore: TokenStore {
    func load() -> (accessToken: String, refreshToken: String, expiresAt: Double)? {
        nil
    }

    func save(accessToken: String, refreshToken: String, expiresAt: Double) {
        // no-op stub
    }

    func clear() {
        // no-op stub
    }
}
