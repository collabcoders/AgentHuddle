import Foundation

/// Decoded native sign-in session (D8, `docs/design/link-probe.md`): `POST /auth/native/token`'s
/// reply is `access_token`, `refresh_token`, `expires_at`, `provider` and `user_id`, sometimes
/// `login_id` (per PM review, `scaffold-round2.md` item D, grepped from the same
/// `hermes_cli/dashboard_auth/routes.py` the round-1 link probe named). One Codable struct, not
/// a bare tuple, so refresh/logout (which need `provider`/`login_id` too) don't need a second
/// shape. Lives in Contract (not `Core/Auth`, which the auth lane owns) so the shared
/// `TokenStore` protocol never depends on a lane-owned type.
public struct StoredSession: Codable, Equatable, Sendable {
    public let accessToken: String
    public let refreshToken: String
    public let expiresAt: Double
    public let provider: String
    public let userId: String
    /// Absent on some providers; required by `POST /auth/native/logout` when present.
    public let loginId: String?

    private enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case expiresAt = "expires_at"
        case provider
        case userId = "user_id"
        case loginId = "login_id"
    }

    public init(accessToken: String, refreshToken: String, expiresAt: Double, provider: String, userId: String, loginId: String?) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
        self.provider = provider
        self.userId = userId
        self.loginId = loginId
    }

    /// True when `now` is at or past `expiresAt` minus a small safety margin.
    public func isExpired(now: Double, marginSeconds: Double = 30) -> Bool {
        now >= expiresAt - marginSeconds
    }
}
