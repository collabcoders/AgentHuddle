import Foundation

/// Network seam for the native sign-in's three POST routes (`hermes_cli/dashboard_auth/routes.py`:
/// `auth_native_token`/`auth_native_refresh`/`auth_native_logout`, read-only — never called
/// against the live dashboard except by `URLSessionAuthTransport` at Johnny's own request).
/// `FakeSessionTransport` (`AuthTests`, Mac-only) copies the real handlers' shapes without any
/// networking.
protocol SessionTransport {
    /// Throws `.notADashboard` when the server at `baseURL` isn't one this app can sign in to.
    func checkDashboard(baseURL: URL) async throws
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
    case notADashboard
}

/// Only follows a redirect to the SAME host the request was sent to (round-2 item 8): a 307/308
/// redirect resends the original POST body verbatim, and these bodies carry the authorization
/// code / refresh token — a redirect (malicious, or merely misconfigured) must never carry that
/// to a different host. Reuses the feed lane's own `RedirectPolicy` (`Core/Feed/FeedClient.swift`,
/// also owned by this lane) rather than a second copy of the same rule.
private final class AuthRedirectDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) {
        guard let originalURL = task.originalRequest?.url, let newURL = request.url,
              RedirectPolicy.mayFollow(from: originalURL, to: newURL)
        else {
            completionHandler(nil)
            return
        }
        completionHandler(request)
    }
}

/// `SessionTransport` over `URLSession`, request/response shapes matching
/// `hermes_cli/dashboard_auth/routes.py` verbatim (`_NativeTokenBody`, `_NativeRefreshBody`,
/// `_NativeLogoutBody`, `_native_tokens`).
final class URLSessionAuthTransport: SessionTransport {
    private let urlSession: URLSession

    init(urlSession: URLSession = URLSessionAuthTransport.makeSession()) {
        self.urlSession = urlSession
    }

    /// Ephemeral (round-2 item 8: no cookies, no cache persisted across sign-in attempts) with
    /// the cross-host-redirect guard above. The default every production call site uses;
    /// `AuthTests`' fakes never touch this.
    private static func makeSession() -> URLSession {
        URLSession(configuration: .ephemeral, delegate: AuthRedirectDelegate(), delegateQueue: nil)
    }

    func checkDashboard(baseURL: URL) async throws {
        var request = URLRequest(url: baseURL.appendingPathComponent("api/status"))
        request.timeoutInterval = 15
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await urlSession.data(for: request)
        } catch {
            throw SessionTransportError.networkError
        }
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard DashboardCheck.supportsSignIn(statusCode: statusCode, data: data) else {
            throw SessionTransportError.notADashboard
        }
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
/// round-2 board) — the case name itself (`notSignedIn`) is frozen. Round-2 item 4: this is the
/// ONLY case that means "signed out" — it also conforms to the feed lane's own `SignedOutError`
/// (`Core/Store/PollingRules.swift`, read-only to this lane) via `AgentHuddleApp.swift`'s
/// existing extension, so `FeedClient`'s token-provider closure can tell "really signed out"
/// apart from "a transient outage while forcing a refresh" without ever importing this type.
enum SessionControllerError: Error, Equatable, Sendable {
    case notSignedIn
}

/// In-process only, never persisted (round-2 item 5: "a failed feed while signed in must still
/// offer Sign out"). `store.linkState` conflates two different causes of `LinkState.failed`: a
/// sign-in attempt that never produced a session, and a feed fetch that failed AFTER Johnny was
/// already signed in — `UI/Settings/SettingsScreen.swift` can't tell those apart from
/// `LinkState` alone (a frozen `Core/Contract` type) without this. CI's headless/snapshot modes
/// never construct a real `SessionController` (`AgentHuddleApp.swift` returns before that), so
/// this stays `false` there, same as the Keychain itself is never touched in those modes.
enum SignedInSignal {
    static var isActive = false
}

/// In-process only (PM correction, swarm board queen 17:51:00): `LinkState.connecting` does NOT
/// mean "a sign-in is in flight" — it also covers the first load after launch, a dashboard URL
/// save, and the demo switch. This is set only while THIS file's own `signIn()` is actually
/// running, so `UI/Settings/SettingsScreen.swift` (via `Core/Auth`'s pure
/// `SettingsButtonRules.decision`) shows "Cancel" only for a real sign-in attempt — never during
/// a slow first load with a valid session, which used to show "Cancel" and, if pressed, call
/// `signOut()` and clear a perfectly good session.
enum SignInSignal {
    static var isRunning = false
}

/// Lets `SessionController` notice a Keychain save that silently failed (round-2 item 6: "a
/// failed save must be a visible sentence, not a silent sign-out") without widening the frozen
/// `Core/Contract.TokenStore` protocol, whose `save` returns `Void`. Only `KeychainTokenStore`
/// conforms; a plain test fake (whose `save` never fails) doesn't need to.
protocol FallibleTokenSave: AnyObject {
    var lastSaveFailed: Bool { get }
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
    /// r4 integration item 8: a generation number for `refreshTask` — each new refresh captures
    /// its own value and only clears `refreshTask` in its `defer` when this still matches by the
    /// time it runs. Comparing `refreshTask` itself doesn't work (by the time an OLD task's
    /// `defer` runs, `self.refreshTask` may already hold a NEWER task that started after
    /// `signOut()` cleared this one's slot) — without this, an old task's `defer` could drop a
    /// newer refresh's slot, letting two refreshes run concurrently sharing one rotating refresh
    /// token, which signs Johnny out.
    private var refreshTaskGeneration = 0
    /// The access token value most recently handed out by `validAccessToken()`/
    /// `refreshedAccessToken()` (round-2 item 3): lets `refreshedAccessToken()` notice "someone
    /// else already refreshed since the now-refused token was read" without `FeedClient` having
    /// to pass that refused token back in (`refreshedTokenProvider` takes no arguments).
    private var lastIssuedAccessToken: String?
    /// Bumped by every `signIn()` call and by `signOut()`. A `signIn()` invocation captures its
    /// own value and checks it again after every suspension point before touching `listener`,
    /// `SignInSignal` or `onStateChange`: a cancelled (or merely superseded) attempt can resume
    /// and finish its catch block AFTER a newer attempt (or an explicit sign-out) already started
    /// — without this check it would wipe out the NEWER attempt's `listener`, falsely report
    /// `.signedOut` over whatever the newer attempt (or sign-out) has already decided, or even
    /// report a late, no-longer-relevant `.live` after Johnny explicitly signed out meanwhile.
    private var signInGeneration = 0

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
        // r4 integration item 10 (demo-first): a Keychain read is real I/O — and a
        // privacy-sensitive one — that must never happen before Johnny has even saved a
        // dashboard URL. `AppDelegate.applicationDidFinishLaunching` constructs a
        // `SessionController` unconditionally on every launch, demo or not, so this check has to
        // live here (the one place that construction funnels through) rather than at the call
        // site. Once a URL IS saved (this launch or an earlier one), the real check still runs,
        // so a returning signed-in user still sees "Sign out" the instant Settings opens.
        if !settings.dashboardURL.isEmpty {
            SignedInSignal.isActive = tokenStore.load() != nil
        }
    }

    /// Opens the system browser at `/auth/native/authorize` (PKCE + state) through the injected
    /// `opener`, waits on the loopback listener for the callback, exchanges the code, saves the
    /// session, then reports `.live`. Reports `.connecting` the moment this starts; `.failed
    /// (message:)` on any error (bad dashboard URL, a provider `error`, wrong `state`, a network
    /// failure, or a session that failed to save — round-2 item 6) — never a raw Swift error
    /// description. Cancelling the `Task` that's awaiting this stops the listener and reports
    /// `.signedOut`, same as starting a second sign-in (the listener itself closes any previous
    /// one — see `LoopbackListener.bind`) or calling `signOut()` mid-attempt (round-2 item 5:
    /// `UI/Settings` routes its "Cancel" button through `signOut()`, since the running sign-in
    /// lives here, in `SessionController`, not in view state that's lost when Settings is torn
    /// down and rebuilt).
    func signIn() async {
        signInGeneration += 1
        let generation = signInGeneration
        SignInSignal.isRunning = true
        onStateChange(.connecting)
        do {
            let baseURL = try PKCE.validatedBaseURL(settings.dashboardURL)
            try await transport.checkDashboard(baseURL: baseURL)
            // Cancelled or superseded during the check: never open a browser for it.
            guard generation == signInGeneration else { return }
            let verifier = PKCE.makeVerifier()
            let challenge = try PKCE.challenge(for: verifier)
            let state = PKCE.makeVerifier(length: 32)
            let listener = makeListener()
            self.listener = listener
            try await listener.bind(expectedState: state)
            guard let authorizeURL = PKCE.authorizeURL(
                baseURL: baseURL, challenge: challenge, redirectPort: listener.port, state: state
            ) else {
                throw SessionControllerError.notSignedIn
            }
            opener(authorizeURL)
            let code = try await withTaskCancellationHandler {
                try await listener.waitForCallback(timeout: 300)
            } onCancel: { [weak listener] in
                listener?.stop()
            }
            let session = try await transport.exchangeCode(baseURL: baseURL, code: code, verifier: verifier)
            // A newer `signIn()` (or an explicit `signOut()`) already took over while the above
            // was in flight — this attempt is stale and must not persist its own session over
            // (or otherwise clobber) whatever the newer one already decided.
            guard generation == signInGeneration else { return }
            tokenStore.save(session)
            self.listener = nil
            SignInSignal.isRunning = false
            if reportIfSaveFailed() { return }
            lastIssuedAccessToken = session.accessToken
            SignedInSignal.isActive = true
            onStateChange(.live)
        } catch is CancellationError {
            guard generation == signInGeneration else { return }
            self.listener = nil
            SignInSignal.isRunning = false
            onStateChange(.signedOut)
        } catch LoopbackError.cancelled {
            guard generation == signInGeneration else { return }
            self.listener = nil
            SignInSignal.isRunning = false
            onStateChange(.signedOut)
        } catch {
            guard generation == signInGeneration else { return }
            self.listener = nil
            SignInSignal.isRunning = false
            onStateChange(.failed(message: Self.message(for: error)))
        }
    }

    /// Best-effort logout call (fire-and-forget: Johnny is signed out locally either way), then
    /// clears the Keychain session. Keeps the dashboard URL and never switches demo mode on —
    /// that is a Settings-only "Show demo team" choice, never an effect of signing out. Also the
    /// "Cancel" path for a sign-in still in flight (round-2 item 5): `listener?.stop()` ends the
    /// pending loopback wait exactly like an explicit cancellation does.
    func signOut() {
        // Invalidates any still-running `signIn()` (not just a cancelled one — even one whose
        // network call happens to succeed right after this) so it can never report `.live` or
        // `.signedOut` over whatever this call decides.
        signInGeneration += 1
        SignInSignal.isRunning = false
        listener?.stop()
        listener = nil
        // Round-3 item 1: a refresh already in flight must not be allowed to finish and act (see
        // `refresh(_:)`'s own staleness check below) — cancel it outright so it stops promptly.
        refreshTask?.cancel()
        refreshTask = nil
        // r4 integration item 8: bumps the generation too, so an already-running refresh's own
        // `defer` (which compares its captured generation against this) never clears a NEWER
        // refresh's slot if one starts before that old task's cleanup actually runs.
        refreshTaskGeneration += 1
        if let session = tokenStore.load(), let baseURL = try? PKCE.validatedBaseURL(settings.dashboardURL) {
            let transport = self.transport
            Task { @MainActor in try? await transport.logout(baseURL: baseURL, session: session) }
        }
        tokenStore.clear()
        lastIssuedAccessToken = nil
        SignedInSignal.isActive = false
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
            lastIssuedAccessToken = session.accessToken
            SignedInSignal.isActive = true
            return session.accessToken
        }
        return try await refresh(session)
    }

    /// A token fetched after the server refused the current one (401), even though
    /// `validAccessToken()`'s own expiry check said it still looked fresh — round-2 item 3:
    /// unlike `validAccessToken()`, this ALWAYS forces a refresh rather than trusting the local
    /// expiry, because the 401 proves the local token is actually bad. Still shares the one
    /// coalesced `refreshTask` with any concurrent `validAccessToken()` refresh; if the stored
    /// session has ALREADY moved on since the token this caller had refused was read (someone
    /// else's refresh completed in between), that newer token is returned directly instead of
    /// refreshing a second time.
    func refreshedAccessToken() async throws -> String {
        guard let session = tokenStore.load() else { throw SessionControllerError.notSignedIn }
        if let lastIssuedAccessToken, session.accessToken != lastIssuedAccessToken {
            self.lastIssuedAccessToken = session.accessToken
            return session.accessToken
        }
        return try await refresh(session)
    }

    /// The only way a network client gets a token: bound to the server that client talks to.
    /// Refuses when the saved dashboard is another origin, also when that changed during the wait,
    /// so a client left over from the previous server can never receive the new server's token.
    func accessToken(for clientBaseURL: URL, forceRefresh: Bool = false) async throws -> String {
        try requireSavedOrigin(clientBaseURL)
        let token = forceRefresh ? try await refreshedAccessToken() : try await validAccessToken()
        try requireSavedOrigin(clientBaseURL)
        return token
    }

    private func requireSavedOrigin(_ clientBaseURL: URL) throws {
        guard let saved = try? PKCE.validatedBaseURL(settings.dashboardURL),
              PKCE.sameOrigin(saved, clientBaseURL) else {
            throw SessionControllerError.notSignedIn
        }
    }

    private func refresh(_ session: StoredSession) async throws -> String {
        if let refreshTask { return try await refreshTask.value }
        // r4 integration item 7: validated and captured BEFORE the Task starts, never read from
        // `self.settings` inside its body — between creating the task and it actually running,
        // Johnny could save a different dashboard URL, and this refresh (started for the OLD
        // session) must never send its token to a NEW host.
        guard let baseURL = try? PKCE.validatedBaseURL(settings.dashboardURL) else {
            throw SessionControllerError.notSignedIn
        }
        // Item 8: see `refreshTaskGeneration`'s own doc comment above.
        refreshTaskGeneration += 1
        let generation = refreshTaskGeneration
        let task = Task { @MainActor [weak self] () async throws -> String in
            guard let self else { throw SessionControllerError.notSignedIn }
            defer {
                if self.refreshTaskGeneration == generation { self.refreshTask = nil }
            }
            // Item 7 (second half): cancellation and "is this session still current" are
            // rechecked right before the network call too — Task scheduling itself can open a
            // gap wide enough for `signOut()`/a newer sign-in to run in between creating this
            // task and it actually starting.
            guard !Task.isCancelled, self.tokenStore.load() == session else {
                throw SessionControllerError.notSignedIn
            }
            do {
                let refreshed = try await self.transport.refresh(baseURL: baseURL, session: session)
                // Round-3 item 1: `session` (the one that STARTED this refresh) may no longer be
                // the stored one by the time the network call returns — `signOut()` may have
                // cleared it, or a newer sign-in/refresh may have replaced it. Acting on a stale
                // refresh here would sign Johnny back in right after he explicitly signed out
                // (saving these new tokens over nothing), or clobber a newer session with an
                // older one.
                guard self.tokenStore.load() == session else {
                    if let newer = self.tokenStore.load() {
                        // Item 9: only hand back a token for the SAME origin THIS refresh was
                        // made for — if the origin changed since, `newer` is a DIFFERENT
                        // server's token; the caller that started this refresh (for `baseURL`)
                        // must never receive a token a server it isn't even talking to issued.
                        guard let current = try? PKCE.validatedBaseURL(self.settings.dashboardURL),
                              PKCE.sameOrigin(current, baseURL) else {
                            throw SessionControllerError.notSignedIn
                        }
                        // Someone else already moved on: don't touch anything they set, just
                        // hand back whatever is current now.
                        return newer.accessToken
                    }
                    // Signed out meanwhile: these new tokens are now orphaned (never saved,
                    // never reported) — revoke them best-effort rather than leaving them live on
                    // the server with nothing local to show for them.
                    let transport = self.transport
                    Task { @MainActor in try? await transport.logout(baseURL: baseURL, session: refreshed) }
                    throw SessionControllerError.notSignedIn
                }
                self.tokenStore.save(refreshed)
                self.lastIssuedAccessToken = refreshed.accessToken
                // Round-2 item 6: a save that silently failed still leaves THIS token usable for
                // the current fetch (it's in hand either way), but must surface as a visible
                // sentence instead of quietly claiming `.live` as if the refresh fully succeeded.
                if self.reportIfSaveFailed() { return refreshed.accessToken }
                SignedInSignal.isActive = true
                self.onStateChange(.live)
                return refreshed.accessToken
            } catch SessionTransportError.sessionExpired {
                // Round-3 item 1 (mirror case): this refresh's OWN session may no longer be
                // current either — don't clear a session a newer sign-in/refresh just saved, and
                // don't report anything over whatever that newer one already decided.
                guard self.tokenStore.load() == session else {
                    throw SessionControllerError.notSignedIn
                }
                self.tokenStore.clear()
                SignedInSignal.isActive = false
                self.onStateChange(.signedOut)
                throw SessionControllerError.notSignedIn
            }
            // Round-2 item 4: a 503 / network error / invalid dashboard URL propagates AS IS —
            // the stored (expired) session is left in place so the next call can try again
            // (D12/item 4: an outage is not a sign-out). `FeedClient` is the one that must not
            // turn this into `.signedOut`; this file never does so itself.
        }
        refreshTask = task
        return try await task.value
    }

    /// Round-2 item 6. Returns `true` (after reporting the one sentence Johnny sees) exactly
    /// when `tokenStore` just told us, via `FallibleTokenSave`, that its last `save` silently
    /// failed — `TokenStore.save` itself returns `Void`, so this is the only way to notice.
    private func reportIfSaveFailed() -> Bool {
        guard let fallible = tokenStore as? FallibleTokenSave, fallible.lastSaveFailed else { return false }
        onStateChange(.failed(message: "Couldn't save your sign-in on this Mac. Try again."))
        return true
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
        case LoopbackError.spoofedError:
            return "Sign-in didn't complete. Try again."
        case LoopbackError.timedOut:
            return "Sign-in timed out. Try again."
        case SessionTransportError.networkError:
            return "Couldn't reach the dashboard. Check your connection and try again."
        case SessionTransportError.notADashboard:
            return "No dashboard answered there. Check the address."
        case SessionTransportError.providerUnreachable:
            return "The dashboard's sign-in provider is unreachable right now."
        default:
            return "Sign-in failed. Try again."
        }
    }
}
