import Foundation

/// PKCE (RFC 7636) maths and the native sign-in URL (D8, `docs/design/link-probe.md`). Per PM
/// review item D: `/auth/native/authorize` needs `code_challenge`, `code_challenge_method=S256`,
/// `redirect_uri` (http, IP literal, no fragment) and `state`; the callback returns `code` and
/// `state`; `/auth/native/token` takes `code` + `code_verifier`.
public enum PKCEError: Error, Equatable, Sendable {
    /// `challenge(for:)` has no real SHA-256 yet — it must never silently return the verifier
    /// unchanged (that looked finished and was not); the auth lane replaces this with CryptoKit.
    case challengeNotImplemented
}

public enum PKCE {
    private static let unreserved = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    /// A random 43-128 char URL-safe verifier.
    public static func makeVerifier(length: Int = 64) -> String {
        String((0..<length).map { _ in unreserved.randomElement()! })
    }

    /// `S256` challenge of `verifier`. Throws until the auth lane replaces this with a real
    /// SHA-256 + base64url digest — returning the verifier unchanged would look finished while
    /// being cryptographically wrong (round-2 fix; it used to return `verifier` as-is).
    public static func challenge(for verifier: String) throws -> String {
        throw PKCEError.challengeNotImplemented
    }

    /// Builds the `GET /auth/native/authorize` URL: `code_challenge`, `code_challenge_method`,
    /// `redirect_uri` (loopback, http, IP literal, no fragment) and `state` (CSRF token, echoed
    /// back by the callback alongside `code`).
    public static func authorizeURL(baseURL: URL, challenge: String, redirectPort: Int, state: String) -> URL? {
        var components = URLComponents(url: baseURL.appendingPathComponent("auth/native/authorize"), resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "redirect_uri", value: "http://127.0.0.1:\(redirectPort)/callback"),
            URLQueryItem(name: "state", value: state),
        ]
        return components?.url
    }
}
