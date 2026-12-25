import Foundation

/// Network seam for the native sign-in's three POST routes (`hermes_cli/dashboard_auth/routes.py`:
/// `auth_native_token`/`auth_native_refresh`/`auth_native_logout`, read-only — never called
/// against the live dashboard except by `URLSessionAuthTransport` at Johnny's own request).
/// `FakeSessionTransport` (`AuthTests`, Mac-only) copies the real handlers' shapes without any
/// networking.
protocol SessionTransport {
    func exchangeCode(baseURL: URL, code: String, verifier: String) async throws -> StoredSession
    func refresh(baseURL: URL, session: StoredSession) async throws -> StoredSession
    func logout(baseURL: URL, session: StoredSession) async throws
}

/// Mirrors the real routes' failure shapes: a 401 on refresh is `{"error": "session_expired"}`
/// (the refresh token itself is dead — sign out); a 503 means the upstream IdP is unreachable
/// (keep the session, the caller retries later); anything else is a plain network/decode failure.
enum SessionTransportError: Error, Equatable, Sendable {
    case sessionExpired
    case providerUnreachable
    case networkError
    case invalidResponse
}

/// `SessionTransport` over `URLSession`, request/response shapes matching
/// `hermes_cli/dashboard_auth/routes.py` verbatim (`_NativeTokenBody`, `_NativeRefreshBody`,
/// `_NativeLogoutBody`, `_native_tokens`).
final class URLSessionAuthTransport: SessionTransport {
    private let urlSession: URLSession

    init(urlSession: URLSession = .shared) {
        self.urlSession = urlSession
    }

    func exchangeCode(baseURL: URL, code: String, verifier: String) async throws -> StoredSession {
        try await post(baseURL.appendingPathComponent("auth/native/token"), body: ["code": code, "code_verifier": verifier])
    }

    func refresh(baseURL: URL, session: StoredSession) async throws -> StoredSession {
        try await post(
            baseURL.appendingPathComponent("auth/native/refresh"),
            body: ["refresh_token": session.refreshToken, "provider": session.provider]
        )
    }

    /// Best-effort: the real route answers `{"revoked": bool}` either way; the caller
    /// (`SessionController.signOut`) clears the local Keychain regardless of this call's result.
    func logout(baseURL: URL, session: StoredSession) async throws {
        var body = ["token": session.refreshToken, "access_token": session.accessToken]
        if let loginId = session.loginId { body["login_id"] = loginId }
        _ = try await send(baseURL.appendingPathComponent("auth/native/logout"), body: body)
    }

    private func post(_ url: URL, body: [String: String]) async throws -> StoredSession {
        let data = try await send(url, body: body)
        guard let session = try? JSONDecoder().decode(StoredSession.self, from: data) else {
            throw SessionTransportError.invalidResponse
        }
        return session
    }

    @discardableResult
    private func send(_ url: URL, body: [String: String]) async throws -> Data {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONEncoder().encode(body)
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await urlSession.data(for: request)
        } catch {
            throw SessionTransportError.networkError
        }
        guard let http = response as? HTTPURLResponse else { throw SessionTransportError.networkError }
        switch http.statusCode {
        case 200..<300: return data
        case 401: throw SessionTransportError.sessionExpired
        case 503: throw SessionTransportError.providerUnreachable
        default: throw SessionTransportError.invalidResponse
        }
    }
}

/// `core` maps this to `LinkState.signedOut` through `SignedOutError` after the merge (queen,
/// round-2 board) — the case name itself (`notSignedIn`) is frozen.
enum SessionControllerError: Error, Equatable, Sendable {
    case notSignedIn
}

/// Drives native PKCE sign-in/out end to end and tells `HuddleStore` (via `onStateChange`) what
/// `LinkState` to show (D8). `UI/Settings/SettingsScreen.swift` and the app delegate call this,
/// never `Core/Auth`/`App/Auth` internals directly. `init`/`signIn`/`signOut`/`validAccessToken`
/// are frozen (queen, round-2 decision: "SessionController init and method signatures stay") —
/// the extra constructor parameters below are all defaulted so the existing
/// `SessionController(tokenStore:settings:)` call site keeps compiling unchanged.
@MainActor
final class SessionController {
    private let tokenStore: TokenStore
    private let settings: AppSettings
    private let transport: SessionTransport
    private let opener: (URL) -> Void
    private let makeListener: () -> LoopbackListening

    /// Called whenever sign-in state changes (signed in / out / failed), so the app delegate can
    /// update `HuddleStore.linkState` without this file depending on `HuddleStore`.
    var onStateChange: (LinkState) -> Void = { _ in }

    private var listener: LoopbackListening?
    private var refreshTask: Task<String, Error>?

    init(
        tokenStore: TokenStore, settings: AppSettings,
        transport: SessionTransport = URLSessionAuthTransport(),
        opener: @escaping (URL) -> Void = BrowserOpener.open,
        makeListener: @escaping () -> LoopbackListening = { LoopbackListener() }
    ) {
        self.tokenStore = tokenStore
        self.settings = settings
        self.transport = transport
        self.opener = opener
        self.makeListener = makeListener
    }

    /// Opens the system browser at `/auth/native/authorize` (PKCE + state) through the injected
    /// `opener`, waits on the loopback listener for the callback, exchanges the code, saves the
    /// session, then reports `.live`. Reports `.connecting` the moment this starts; `.failed
    /// (message:)` on any error (bad dashboard URL, a provider `error`, wrong `state`, a network
    /// failure) — never a raw Swift error description. Cancelling the `Task` that's awaiting this
    /// (the Settings "Cancel" button does exactly that) stops the listener and reports
    /// `.signedOut`, same as starting a second sign-in (the listener itself closes any previous
    /// one — see `LoopbackListener.bind`).
    func signIn() async {
        onStateChange(.connecting)
        do {
            let baseURL = try PKCE.validatedBaseURL(settings.dashboardURL)
            let verifier = PKCE.makeVerifier()
            let challenge = try PKCE.challenge(for: verifier)
            let state = PKCE.makeVerifier(length: 32)
            let listener = makeListener()
            self.listener = listener
            try await listener.bind()
            guard let authorizeURL = PKCE.authorizeURL(
                baseURL: baseURL, challenge: challenge, redirectPort: listener.port, state: state
            ) else {
                throw SessionControllerError.notSignedIn
            }
            opener(authorizeURL)
            let code = try await withTaskCancellationHandler {
                try await listener.waitForCallback(expectedState: state, timeout: 300)
            } onCancel: { [weak listener] in
                listener?.stop()
            }
            let session = try await transport.exchangeCode(baseURL: baseURL, code: code, verifier: verifier)
            tokenStore.save(session)
            self.listener = nil
            onStateChange(.live)
        } catch is CancellationError {
            self.listener = nil
            onStateChange(.signedOut)
        } catch LoopbackError.cancelled {
            self.listener = nil
            onStateChange(.signedOut)
        } catch {
            self.listener = nil
            onStateChange(.failed(message: Self.message(for: error)))
        }
    }

    /// Best-effort logout call (fire-and-forget: Johnny is signed out locally either way), then
    /// clears the Keychain session. Keeps the dashboard URL and never switches demo mode on —
    /// that is a Settings-only "Show demo team" choice, never an effect of signing out.
    func signOut() {
        listener?.stop()
        listener = nil
        if let session = tokenStore.load(), let baseURL = try? PKCE.validatedBaseURL(settings.dashboardURL) {
            let transport = self.transport
            Task { @MainActor in try? await transport.logout(baseURL: baseURL, session: session) }
        }
        tokenStore.clear()
        onStateChange(.signedOut)
    }

    /// The access token to use right now — refreshing first if it's near expiry
    /// (`StoredSession.isExpired`). Throws `.notSignedIn` when there is no valid session
    /// (`FeedClient`/`AnswerSocket` both go through this, never read the Keychain directly).
    /// Parallel callers share ONE refresh (the refresh token rotates; a second use would sign
    /// Johnny out) via `refreshTask`.
    func validAccessToken() async throws -> String {
        guard let session = tokenStore.load() else { throw SessionControllerError.notSignedIn }
        if !session.isExpired(now: Date().timeIntervalSince1970) {
            return session.accessToken
        }
        return try await refresh(session)
    }

    /// A token fetched after the server refused the current one (401), even if that one has not
    /// expired yet. Stub: lane `auth` makes it force a refresh (sharing `refreshTask`).
    func refreshedAccessToken() async throws -> String {
        try await validAccessToken()
    }

    private func refresh(_ session: StoredSession) async throws -> String {
        if let refreshTask { return try await refreshTask.value }
        let task = Task { @MainActor [weak self] () async throws -> String in
            guard let self else { throw SessionControllerError.notSignedIn }
            defer { self.refreshTask = nil }
            do {
                let baseURL = try PKCE.validatedBaseURL(self.settings.dashboardURL)
                let refreshed = try await self.transport.refresh(baseURL: baseURL, session: session)
                self.tokenStore.save(refreshed)
                self.onStateChange(.live)
                return refreshed.accessToken
            } catch SessionTransportError.sessionExpired {
                self.tokenStore.clear()
                self.onStateChange(.signedOut)
                throw SessionControllerError.notSignedIn
            }
            // A 503 / network error / invalid dashboard URL propagates as-is: the stored
            // (expired) session is left in place so the NEXT call can try again (D12: never
            // silently drop a real session over a transient outage).
        }
        refreshTask = task
        return try await task.value
    }

    /// Maps an internal error to the one sentence Settings shows next to "Retry" — never a raw
    /// Swift enum name, and never the `code`/`state`/token values involved.
    private static func message(for error: Error) -> String {
        switch error {
        case DashboardURLError.empty, DashboardURLError.invalidURL, DashboardURLError.notHTTPS:
            return "Enter a valid dashboard URL in Settings, then try again."
        case LoopbackError.bindFailed:
            return "Couldn't open a local port for sign-in. Try again."
        case LoopbackError.stateMismatch:
            return "That sign-in link didn't match this attempt. Try again."
        case LoopbackError.provider(let detail):
            return "Sign-in didn't complete: \(detail)."
        case LoopbackError.timedOut:
            return "Sign-in timed out. Try again."
        case SessionTransportError.networkError:
            return "Couldn't reach the dashboard. Check your connection and try again."
        case SessionTransportError.providerUnreachable:
            return "The dashboard's sign-in provider is unreachable right now."
        default:
            return "Sign-in failed. Try again."
        }
    }
}
