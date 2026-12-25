import Foundation

/// PKCE (RFC 7636) maths and the native sign-in URL (auth lane owns this file;
/// `docs/design/link-probe.md`). The verifier/challenge here are plain stand-ins — the lane
/// replaces `challenge(for:)` with a real SHA-256 (CryptoKit on the Mac build) before sign-in
/// is wired up; nothing in the scaffold depends on it being cryptographically real yet.
public enum PKCE {
    private static let unreserved = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    /// A random 43-128 char URL-safe verifier.
    public static func makeVerifier(length: Int = 64) -> String {
        String((0..<length).map { _ in unreserved.randomElement()! })
    }

    /// Stub `S256` challenge. TODO(auth lane): real SHA-256 + base64url of `verifier`.
    public static func challenge(for verifier: String) -> String {
        verifier
    }

    /// Builds the `GET /auth/native/authorize` URL for a given dashboard base URL.
    public static func authorizeURL(baseURL: URL, challenge: String, redirectPort: Int) -> URL? {
        var components = URLComponents(url: baseURL.appendingPathComponent("auth/native/authorize"), resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "redirect_uri", value: "http://127.0.0.1:\(redirectPort)/callback"),
        ]
        return components?.url
    }
}

/// Decoded `POST /auth/native/token` / `/auth/native/refresh` response (auth lane owns this file).
public struct NativeToken: Codable, Equatable, Sendable {
    public let accessToken: String
    public let refreshToken: String
    public let expiresAt: Double

    private enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case expiresAt = "expires_at"
    }

    public init(accessToken: String, refreshToken: String, expiresAt: Double) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
    }

    /// True when `now` is at or past `expiresAt` minus a small safety margin.
    public func isExpired(now: Double, marginSeconds: Double = 30) -> Bool {
        now >= expiresAt - marginSeconds
    }
}
