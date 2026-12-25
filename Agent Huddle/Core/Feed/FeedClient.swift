import Foundation

/// One HTTP response as the feed lane needs it: enough to decide signed-out/not-installed/server
/// trouble before ever trying to decode a body as JSON. A transport that cannot reach the server
/// at all (DNS, timeout, connection refused) throws instead of returning one of these.
public struct TransportResponse: Sendable {
    public let statusCode: Int
    public let data: Data
    /// The response's own `Content-Type` header, verbatim; nil when the server didn't send one.
    public let contentType: String?

    public init(statusCode: Int, data: Data, contentType: String?) {
        self.statusCode = statusCode
        self.data = data
        self.contentType = contentType
    }
}

/// Minimal transport seam so the feed client is testable without real networking (feed lane
/// owns this file and its tests). Returns whatever HTTP response came back (any status code);
/// throws only when the request itself couldn't complete (network error).
public protocol HTTPTransport: Sendable {
    func get(_ url: URL, bearerToken: String) async throws -> TransportResponse
}

/// Every way `FeedClient.fetch()` can fail, each with one plain sentence a user can read (never
/// a Swift case name) through `LocalizedError`. `core`'s `SignedOutError` protocol (`Core/Store`)
/// is expected to be conformed onto `.signedOut` after the merge (board contract, queen
/// 14:48:19) — this file does not know that protocol and must not reference it.
public enum FeedClientError: LocalizedError, Equatable, Sendable {
    /// No valid session: the initial token request failed, or a retried request after a fresh
    /// token still came back 401, or the response was a login page / HTML body instead of the
    /// feed (a redirect-to-login is indistinguishable from "signed out" once followed).
    case signedOut
    /// 404: the `huddle` dashboard plugin isn't mounted on this server at all.
    case notInstalled
    /// 5xx from the server.
    case serverError
    /// The transport itself threw (DNS, timeout, connection refused, TLS failure, …).
    case networkError
    /// The body didn't decode as `HuddleFeed` at all, or decoded but its `version` is greater
    /// than 1 (a future incompatible shape this app build doesn't understand yet). Both read the
    /// same to the user: the app is too old for what the server sent.
    case needsUpdate
    /// Any other status code this app has no specific handling for.
    case unexpectedStatus

    public var errorDescription: String? {
        switch self {
        case .signedOut:
            return "You're signed out. Sign in again to see the team feed."
        case .notInstalled:
            return "The team feed is not installed on the server"
        case .serverError:
            return "The team feed server is having trouble right now. Try again shortly."
        case .networkError:
            return "Couldn't reach the team feed. Check your connection and try again."
        case .needsUpdate:
            return "This app needs an update to read the team feed"
        case .unexpectedStatus:
            return "The team feed returned an unexpected response."
        }
    }
}

/// Whether a response body counts as "signed out" rather than a feed to decode (feed lane): a
/// gateway that isn't happy with the token often answers with a login page instead of a 401 —
/// by `Content-Type`, or by sniffing the body when the server mislabels it. Pure and testable on
/// Linux (no networking).
public enum FeedResponseRules {
    public static func looksLikeHTML(contentType: String?, data: Data) -> Bool {
        if let contentType, contentType.lowercased().contains("text/html") { return true }
        guard let prefix = String(data: data.prefix(512), encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !prefix.isEmpty
        else { return false }
        return prefix.hasPrefix("<!doctype html") || prefix.hasPrefix("<html")
    }
}

/// Whether the Bearer token may follow an HTTP redirect (feed lane): only ever to the SAME host
/// as the original request, so a redirect (malicious or merely misconfigured) can never carry
/// the token to a different host. Pure and testable on Linux; `URLSessionTransport` is the only
/// caller, from its `URLSessionTaskDelegate` redirect callback.
public enum RedirectPolicy {
    public static func mayFollow(from original: URL, to redirected: URL) -> Bool {
        guard let originalHost = original.host?.lowercased(), !originalHost.isEmpty,
              let redirectedHost = redirected.host?.lowercased(), !redirectedHost.isEmpty
        else { return false }
        return originalHost == redirectedHost
    }
}

/// Polls the `huddle` dashboard plugin over an injected transport (feed lane owns this file).
/// `tokenProvider` is `async throws` (round-2, item C) so it can go through the auth lane's
/// `SessionController.validAccessToken()` — refreshing a near-expired token, or throwing
/// "signed out" — without `FeedClient` knowing anything about sign-in.
public final class FeedClient: FeedSource, @unchecked Sendable {
    private let baseURL: URL
    private let transport: HTTPTransport
    private let tokenProvider: @Sendable () async throws -> String

    /// `refreshedTokenProvider` gives the token for the single retry after a 401; without it the
    /// retry would resend the token the server just refused.
    private let refreshedTokenProvider: @Sendable () async throws -> String

    public init(
        baseURL: URL, transport: HTTPTransport,
        refreshedTokenProvider: (@Sendable () async throws -> String)? = nil,
        tokenProvider: @escaping @Sendable () async throws -> String
    ) {
        self.baseURL = baseURL
        self.transport = transport
        self.tokenProvider = tokenProvider
        self.refreshedTokenProvider = refreshedTokenProvider ?? tokenProvider
    }

    public func fetch() async throws -> HuddleFeed {
        try await fetchAttempt(isRetry: false)
    }

    /// `isRetry == true` is the single extra attempt after a 401: a fresh token, one more GET,
    /// then signed out for good if that still fails. Never retries more than once.
    private func fetchAttempt(isRetry: Bool) async throws -> HuddleFeed {
        let token: String
        do {
            token = try await (isRetry ? refreshedTokenProvider() : tokenProvider())
        } catch {
            throw FeedClientError.signedOut
        }

        let url = baseURL.appendingPathComponent("api/plugins/huddle/feed")
        let response: TransportResponse
        do {
            response = try await transport.get(url, bearerToken: token)
        } catch {
            throw FeedClientError.networkError
        }

        switch response.statusCode {
        case 200..<300:
            break
        case 401:
            if isRetry { throw FeedClientError.signedOut }
            return try await fetchAttempt(isRetry: true)
        case 404:
            throw FeedClientError.notInstalled
        case 500..<600:
            throw FeedClientError.serverError
        default:
            throw FeedClientError.unexpectedStatus
        }

        // A login page (redirected into, or served directly with a 200) is signed-out, never a
        // decoding error — checked before we ever hand the body to JSONDecoder.
        if FeedResponseRules.looksLikeHTML(contentType: response.contentType, data: response.data) {
            throw FeedClientError.signedOut
        }

        let decoded: HuddleFeed
        do {
            decoded = try JSONDecoder().decode(HuddleFeed.self, from: response.data)
        } catch {
            throw FeedClientError.needsUpdate
        }
        guard decoded.version <= 1 else {
            throw FeedClientError.needsUpdate
        }
        return decoded
    }
}

/// Polling/staleness rule (D12: the list never goes quietly stale).
public enum FeedStaleness {
    public static func linkState(lastSuccessAt: Double?, now: Double, staleAfterSeconds: Double = 30) -> LinkState {
        guard let lastSuccessAt else { return .connecting }
        let age = now - lastSuccessAt
        return age > staleAfterSeconds ? .stale(since: lastSuccessAt) : .live
    }
}
