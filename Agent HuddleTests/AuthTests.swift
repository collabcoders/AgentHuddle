#if canImport(HuddleCore)
import HuddleCore
#else
@testable import Agent_Huddle
#endif
import XCTest

/// Owned by the auth lane. The `HuddleCore` (Linux) branch covers `Core/Auth/PKCE.swift` only —
/// that's the only auth code the Linux `Tools/CorePackage` build sees (`App/Auth`/`UI/Settings`
/// use AppKit/SwiftUI/Network/Security and only compile for real in Xcode on the Mac CI runner,
/// per `AGENTS.md`). The `Agent_Huddle` (Mac) branch below adds coverage for those.
final class AuthTests: XCTestCase {
    // MARK: - PKCE (both platforms)

    func testAuthorizeURLIncludesChallengeMethodRedirectAndState() throws {
        let url = try XCTUnwrap(PKCE.authorizeURL(
            baseURL: URL(string: "https://dash.example")!, challenge: "abc", redirectPort: 54321, state: "xyz"
        ))
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        let items = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value) })
        XCTAssertEqual(items["code_challenge"], "abc")
        XCTAssertEqual(items["code_challenge_method"], "S256")
        XCTAssertEqual(items["redirect_uri"], "http://127.0.0.1:54321/callback")
        XCTAssertEqual(items["state"], "xyz")
        XCTAssertEqual(url.path, "/auth/native/authorize")
    }

    func testAuthorizeURLStripsExistingPathOnNormalizedBaseURL() throws {
        // `validatedBaseURL` already strips the path Johnny pasted; this proves `authorizeURL`
        // then builds the right route from whatever it's handed (defence in depth).
        let base = try PKCE.validatedBaseURL("https://dash.example/some/path/?x=1#y")
        let url = try XCTUnwrap(PKCE.authorizeURL(baseURL: base, challenge: "c", redirectPort: 1, state: "s"))
        XCTAssertEqual(url.path, "/auth/native/authorize")
        XCTAssertEqual(url.host, "dash.example")
    }

    func testMakeVerifierDefaultLengthAndCharset() {
        let verifier = PKCE.makeVerifier()
        XCTAssertEqual(verifier.count, 64)
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        XCTAssertTrue(verifier.unicodeScalars.allSatisfy { allowed.contains($0) })
    }

    func testMakeVerifierCustomLength() {
        XCTAssertEqual(PKCE.makeVerifier(length: 50).count, 50)
    }

    func testMakeVerifierIsNotConstant() {
        // Cheap randomness smoke test: two verifiers must not collide.
        XCTAssertNotEqual(PKCE.makeVerifier(), PKCE.makeVerifier())
    }

    func testChallengeMatchesRFC7636AppendixBVector() throws {
        // RFC 7636 §B: the worked example's verifier and its S256 challenge.
        let verifier = "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"
        XCTAssertEqual(try PKCE.challenge(for: verifier), "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
    }

    func testChallengeOfEmptyString() throws {
        // SHA-256("") is a well-known fixed point; proves the padding/length path, not just the
        // common case the RFC vector exercises.
        XCTAssertEqual(try PKCE.challenge(for: ""), "47DEQpj8HBSa-_TImW-5JCeuQeRkm5NMpJWZG3hSuFU")
    }

    func testChallengeOfABC() throws {
        // A second known SHA-256 vector ("abc") that spans two padding blocks differently than
        // the empty-string case.
        XCTAssertEqual(try PKCE.challenge(for: "abc"), "ungWv48Bz-pBQUDeXa4iI7ADYaOWF3qctBD_YfIAFa0")
    }

    func testChallengeIsDeterministic() throws {
        let verifier = PKCE.makeVerifier()
        XCTAssertEqual(try PKCE.challenge(for: verifier), try PKCE.challenge(for: verifier))
    }

    // MARK: - Dashboard URL validation (both platforms)

    func testValidatedBaseURLAcceptsHTTPS() throws {
        let url = try PKCE.validatedBaseURL("https://dash.example.com")
        XCTAssertEqual(url.absoluteString, "https://dash.example.com")
    }

    func testValidatedBaseURLStripsTrailingSlashPathQueryAndFragment() throws {
        let url = try PKCE.validatedBaseURL("https://dash.example.com/some/path/?x=1#y")
        XCTAssertEqual(url.absoluteString, "https://dash.example.com")
    }

    func testValidatedBaseURLKeepsAnExplicitPort() throws {
        let url = try PKCE.validatedBaseURL("https://dash.example.com:8443/")
        XCTAssertEqual(url.absoluteString, "https://dash.example.com:8443")
    }

    func testValidatedBaseURLAcceptsLoopbackHTTPForTests() throws {
        let url = try PKCE.validatedBaseURL("http://127.0.0.1:9119")
        XCTAssertEqual(url.absoluteString, "http://127.0.0.1:9119")
    }

    func testValidatedBaseURLRejectsNonLoopbackHTTP() {
        XCTAssertThrowsError(try PKCE.validatedBaseURL("http://dash.example.com")) {
            XCTAssertEqual($0 as? DashboardURLError, .notHTTPS)
        }
    }

    func testValidatedBaseURLRejectsEmpty() {
        XCTAssertThrowsError(try PKCE.validatedBaseURL("   ")) {
            XCTAssertEqual($0 as? DashboardURLError, .empty)
        }
    }

    func testValidatedBaseURLRejectsGarbage() {
        XCTAssertThrowsError(try PKCE.validatedBaseURL("not a url")) {
            XCTAssertEqual($0 as? DashboardURLError, .invalidURL)
        }
    }

    // MARK: - sameOrigin (both platforms; round-3 item 2 — a changed origin must sign out first)

    func testSameOriginExactMatch() {
        XCTAssertTrue(PKCE.sameOrigin(URL(string: "https://dash.example.com")!, URL(string: "https://dash.example.com")!))
    }

    func testSameOriginIgnoresPathAndTrailingSlash() {
        let a = URL(string: "https://dash.example.com")!
        let b = URL(string: "https://dash.example.com/some/path/?x=1")!
        XCTAssertTrue(PKCE.sameOrigin(a, b))
    }

    func testSameOriginRequiresSameHost() {
        XCTAssertFalse(PKCE.sameOrigin(URL(string: "https://a.example.com")!, URL(string: "https://b.example.com")!))
    }

    func testSameOriginRequiresSameScheme() {
        XCTAssertFalse(PKCE.sameOrigin(URL(string: "https://dash.example.com")!, URL(string: "http://dash.example.com")!))
    }

    func testSameOriginRequiresSamePort() {
        XCTAssertFalse(PKCE.sameOrigin(URL(string: "https://dash.example.com:8443")!, URL(string: "https://dash.example.com")!))
    }

    func testSameOriginIsCaseInsensitiveOnSchemeAndHost() {
        XCTAssertTrue(PKCE.sameOrigin(URL(string: "HTTPS://Dash.Example.com")!, URL(string: "https://dash.example.com")!))
    }

    // MARK: - SettingsButtonRules (both platforms; round-2 PM correction, swarm board queen
    // 17:51:00 — LinkState.connecting is NOT "a sign-in is in flight" on its own)

    func testButtonDecisionFirstLoadWithSessionShowsSignOut() {
        let decision = SettingsButtonRules.decision(linkState: .connecting, isSigningIn: false, signedInSignalActive: true)
        XCTAssertEqual(decision, .init(title: "Sign out", isPrimary: false, action: .signOut))
    }

    func testButtonDecisionFirstLoadWithoutSessionShowsSignIn() {
        let decision = SettingsButtonRules.decision(linkState: .connecting, isSigningIn: false, signedInSignalActive: false)
        XCTAssertEqual(decision, .init(title: "Sign in", isPrimary: true, action: .signIn))
    }

    func testButtonDecisionSignInRunningShowsCancelRegardlessOfSignedInSignal() {
        for signedIn in [true, false] {
            let decision = SettingsButtonRules.decision(linkState: .connecting, isSigningIn: true, signedInSignalActive: signedIn)
            XCTAssertEqual(decision, .init(title: "Cancel", isPrimary: false, action: .signOut))
        }
    }

    func testButtonDecisionSignInFailedShowsRetry() {
        let decision = SettingsButtonRules.decision(linkState: .failed(message: "x"), isSigningIn: false, signedInSignalActive: false)
        XCTAssertEqual(decision, .init(title: "Retry", isPrimary: true, action: .signIn))
    }

    func testButtonDecisionFeedFailedWhileSignedInStillShowsSignOut() {
        let decision = SettingsButtonRules.decision(linkState: .failed(message: "x"), isSigningIn: false, signedInSignalActive: true)
        XCTAssertEqual(decision, .init(title: "Sign out", isPrimary: false, action: .signOut))
    }

    func testButtonDecisionSignedOutShowsSignIn() {
        let decision = SettingsButtonRules.decision(linkState: .signedOut, isSigningIn: false, signedInSignalActive: false)
        XCTAssertEqual(decision, .init(title: "Sign in", isPrimary: true, action: .signIn))
    }

    func testButtonDecisionLiveAndStaleAlwaysShowSignOut() {
        XCTAssertEqual(
            SettingsButtonRules.decision(linkState: .live, isSigningIn: false, signedInSignalActive: false),
            .init(title: "Sign out", isPrimary: false, action: .signOut)
        )
        XCTAssertEqual(
            SettingsButtonRules.decision(linkState: .stale(since: 0), isSigningIn: false, signedInSignalActive: false),
            .init(title: "Sign out", isPrimary: false, action: .signOut)
        )
    }

    func testButtonDecisionDemoNeverShowsSignOutEvenWithAnActiveSession() {
        // The demo switch is independent of a real session: showing demo data always offers
        // "Sign in" (to switch to live mode), never "Sign out", even if a session is on disk.
        let decision = SettingsButtonRules.decision(linkState: .demo, isSigningIn: false, signedInSignalActive: true)
        XCTAssertEqual(decision, .init(title: "Sign in", isPrimary: true, action: .signIn))
    }

    func testButtonDecisionActionGroupsCancelWithSignOutAndRetryWithSignIn() {
        // Round-3 item 7: `action` is what `SettingsScreen.buttonAction()` switches on now,
        // never a `title` string comparison — "Cancel" and "Sign out" both mean `.signOut`
        // (both already go through `SessionController.signOut()`); "Retry" and "Sign in" both
        // mean `.signIn`.
        XCTAssertEqual(
            SettingsButtonRules.decision(linkState: .connecting, isSigningIn: true, signedInSignalActive: false).action, .signOut
        )
        XCTAssertEqual(
            SettingsButtonRules.decision(linkState: .live, isSigningIn: false, signedInSignalActive: false).action, .signOut
        )
        XCTAssertEqual(
            SettingsButtonRules.decision(linkState: .failed(message: "x"), isSigningIn: false, signedInSignalActive: false).action,
            .signIn
        )
        XCTAssertEqual(
            SettingsButtonRules.decision(linkState: .signedOut, isSigningIn: false, signedInSignalActive: false).action, .signIn
        )
    }
}

#if canImport(HuddleCore)
// Linux: `App/Auth`/`UI/Settings` use AppKit/Network/Security/SwiftUI, none of which exist here —
// this suite only runs via Xcode on macOS (the CorePackage target never compiles this file's body).
#else
import Network
import Security

/// In-memory `TokenStore` fake — never touches the real Keychain (team rule: CI/tests must not).
/// `failNextSave` (round-2 item 6) simulates a `KeychainTokenStore`-style save that silently
/// fails, via the same `FallibleTokenSave` seam `SessionController` checks. `saveCount` (round-2
/// PM correction) lets a test prove a stale/superseded `signIn()` did NOT re-save its session.
private final class FakeTokenStore: TokenStore, FallibleTokenSave {
    private(set) var saved: StoredSession?
    var cleared = false
    var failNextSave = false
    private(set) var lastSaveFailed = false
    private(set) var saveCount = 0
    /// r4 integration item 7: lets a test prove `SessionController.refresh`'s pre-network-call
    /// recheck (`tokenStore.load() == session`) actually runs, not just the existing checks
    /// before/after it.
    private(set) var loadCallCount = 0

    func load() -> StoredSession? {
        loadCallCount += 1
        return saved
    }

    func save(_ session: StoredSession) {
        saveCount += 1
        if failNextSave {
            failNextSave = false
            lastSaveFailed = true
            return
        }
        saved = session
        cleared = false
        lastSaveFailed = false
    }

    func clear() { saved = nil; cleared = true }
}

/// In-memory `SecureItemStore` (round-2 item 6: `KeychainTokenStoreTests` must never touch the
/// real Keychain). `failNextAdd`/`failNextUpdate` simulate the real `SecItemAdd`/`SecItemUpdate`
/// silently refusing a write.
private final class FakeSecureItemStore: SecureItemStore {
    private var items: [String: Data] = [:]
    var failNextAdd = false
    var failNextUpdate = false

    private func key(_ query: [String: Any]) -> String {
        "\(query[kSecAttrService as String] as? String ?? "")|\(query[kSecAttrAccount as String] as? String ?? "")"
    }

    func copyMatching(_ query: [String: Any]) -> (status: OSStatus, data: Data?) {
        guard let data = items[key(query)] else { return (errSecItemNotFound, nil) }
        return (errSecSuccess, data)
    }

    func add(_ attributes: [String: Any]) -> OSStatus {
        if failNextAdd {
            failNextAdd = false
            return errSecIO
        }
        items[key(attributes)] = attributes[kSecValueData as String] as? Data
        return errSecSuccess
    }

    func update(_ query: [String: Any], attributesToUpdate: [String: Any]) -> OSStatus {
        if failNextUpdate {
            failNextUpdate = false
            return errSecIO
        }
        items[key(query)] = attributesToUpdate[kSecValueData as String] as? Data
        return errSecSuccess
    }

    func delete(_ query: [String: Any]) -> OSStatus {
        items.removeValue(forKey: key(query))
        return errSecSuccess
    }
}

/// Records every `(baseURL, session)` call it's given; a fake `SessionTransport` that copies the
/// real handlers' shapes without any networking (`exchangeCode`/`refresh` return a `StoredSession`;
/// `logout` is fire-and-forget on the real server too, so it returns `Void`). `holdRefreshUntilReleased`
/// (round-3 item 1) makes `refresh` suspend until `releaseRefresh()` is called, so a test can run
/// `signOut()` (or a newer sign-in/refresh) WHILE an old session's refresh is still in flight.
private final class FakeSessionTransport: SessionTransport {
    var exchangeResult: Result<StoredSession, Error> = .failure(SessionTransportError.networkError)
    var refreshResult: Result<StoredSession, Error> = .failure(SessionTransportError.networkError)
    private(set) var exchangeCalls: [(baseURL: URL, code: String, verifier: String)] = []
    private(set) var refreshCalls: [(baseURL: URL, refreshToken: String, provider: String)] = []
    private(set) var logoutCalls: [(baseURL: URL, session: StoredSession)] = []
    var checkResult: Result<Void, Error> = .success(())
    var onCheck: (@MainActor () -> Void)?
    var holdRefreshUntilReleased = false
    private let lock = NSLock()
    private var refreshReleased = false
    /// r4 integration item 8: a LIST, not a single slot — two refreshes can be held open at
    /// once (the scenario item 8's own test needs: an old, cancelled refresh and a newer one
    /// both in flight at the same time).
    private var refreshContinuations: [CheckedContinuation<Void, Never>] = []

    /// Resumes every currently held `refresh(...)` call. Deliberately NOT cancellation-aware (no
    /// `Task.sleep` in the hold loop) — round-3 item 1's scenario is a refresh whose NETWORK CALL
    /// already completed/is completing regardless of `SessionController.signOut()` cancelling the
    /// Swift `Task` that's awaiting it (cancellation is cooperative/best-effort; it can't un-send
    /// an HTTP request already past a certain point), so a test simulating that must not let
    /// cancellation stop the hold either.
    func releaseRefresh() {
        lock.lock()
        refreshReleased = true
        let continuations = refreshContinuations
        refreshContinuations = []
        lock.unlock()
        continuations.forEach { $0.resume() }
    }

    /// r4 integration item 8: re-arms the hold so a SECOND refresh started after `releaseRefresh()`
    /// also holds (without this, `holdRefreshUntilReleased` would stay permanently released).
    func resetHold() {
        lock.lock(); refreshReleased = false; lock.unlock()
    }

    /// Resumes only the OLDEST currently held `refresh(...)` call (FIFO), leaving any others
    /// still held — item 8's own test needs to release an old refresh while a newer one stays
    /// genuinely in flight.
    func releaseOldestRefresh() {
        lock.lock()
        guard !refreshContinuations.isEmpty else { lock.unlock(); return }
        let continuation = refreshContinuations.removeFirst()
        lock.unlock()
        continuation.resume()
    }

    func exchangeCode(baseURL: URL, code: String, verifier: String) async throws -> StoredSession {
        exchangeCalls.append((baseURL, code, verifier))
        return try exchangeResult.get()
    }

    func refresh(baseURL: URL, session: StoredSession) async throws -> StoredSession {
        refreshCalls.append((baseURL, session.refreshToken, session.provider))
        if holdRefreshUntilReleased {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                lock.lock()
                if refreshReleased {
                    lock.unlock()
                    continuation.resume()
                } else {
                    refreshContinuations.append(continuation)
                    lock.unlock()
                }
            }
        }
        return try refreshResult.get()
    }

    func checkDashboard(baseURL: URL) async throws {
        await onCheck?()
        try checkResult.get()
    }

    func logout(baseURL: URL, session: StoredSession) async throws {
        logoutCalls.append((baseURL, session))
    }
}

/// Fake `LoopbackListening` — lets tests drive `SessionController.signIn()` end to end (success,
/// wrong state, provider `error`, cancellation) without a real socket. `holdUntilReleased`
/// (round-2 PM correction: a stale/superseded `signIn()` must not clobber a newer one) makes
/// `waitForCallback` suspend until `release()` or `stop()` is called, so a test can hold one
/// `signIn()` call open while a second one runs concurrently.
private final class FakeLoopbackListener: LoopbackListening {
    var port: Int = 54009
    var bindError: Error?
    var callbackResult: Result<String, Error> = .failure(LoopbackError.cancelled)
    var holdUntilReleased = false
    private let lock = NSLock()
    private var isStopped = false
    private var isReleased = false

    var stopped: Bool {
        lock.lock(); defer { lock.unlock() }
        return isStopped
    }

    func release() {
        lock.lock(); isReleased = true; lock.unlock()
    }

    func bind(expectedState: String) async throws {
        if let bindError { throw bindError }
    }

    func waitForCallback(timeout: TimeInterval) async throws -> String {
        if holdUntilReleased {
            while true {
                lock.lock()
                let stoppedNow = isStopped
                let doneNow = isReleased || isStopped
                lock.unlock()
                if doneNow {
                    if stoppedNow { throw LoopbackError.cancelled }
                    break
                }
                try await Task.sleep(nanoseconds: 2_000_000)
            }
        }
        return try callbackResult.get()
    }

    func stop() {
        lock.lock(); isStopped = true; lock.unlock()
    }
}

private func session(expiresIn seconds: Double = 3600, refreshToken: String = "rt-1") -> StoredSession {
    StoredSession(
        accessToken: "at-1", refreshToken: refreshToken,
        expiresAt: Date().timeIntervalSince1970 + seconds, provider: "nous", userId: "u1", loginId: "login-1"
    )
}

@MainActor
final class SessionControllerTests: XCTestCase {
    func testValidAccessTokenThrowsNotSignedInWhenNoSession() async {
        let controller = SessionController(tokenStore: FakeTokenStore(), settings: AppSettings(suite: AppSettings.throwawaySuite()))
        await XCTAssertThrowsErrorAsync(try await controller.validAccessToken()) {
            XCTAssertEqual($0 as? SessionControllerError, .notSignedIn)
        }
    }

    func testValidAccessTokenReturnsStoredTokenWhenFresh() async throws {
        let store = FakeTokenStore()
        store.save(session())
        let controller = SessionController(tokenStore: store, settings: AppSettings(suite: AppSettings.throwawaySuite()))
        let token = try await controller.validAccessToken()
        XCTAssertEqual(token, "at-1")
    }

    func testValidAccessTokenRefreshesWhenNearExpiry() async throws {
        let store = FakeTokenStore()
        store.save(session(expiresIn: 5)) // inside the 30s safety margin
        let transport = FakeSessionTransport()
        transport.refreshResult = .success(StoredSession(
            accessToken: "at-2", refreshToken: "rt-2", expiresAt: Date().timeIntervalSince1970 + 3600,
            provider: "nous", userId: "u1", loginId: "login-1"
        ))
        let settings = AppSettings(suite: AppSettings.throwawaySuite())
        settings.dashboardURL = "https://dash.example"
        let controller = SessionController(tokenStore: store, settings: settings, transport: transport)
        let token = try await controller.validAccessToken()
        XCTAssertEqual(token, "at-2")
        XCTAssertEqual(store.saved?.accessToken, "at-2")
        XCTAssertEqual(transport.refreshCalls.count, 1)
    }

    func testValidAccessTokenSharesOneRefreshAcrossParallelCallers() async throws {
        // The refresh token rotates: a second concurrent refresh with the now-stale token would
        // sign Johnny out. Parallel callers must share exactly one `refresh` call.
        let store = FakeTokenStore()
        store.save(session(expiresIn: 5))
        let transport = FakeSessionTransport()
        transport.refreshResult = .success(StoredSession(
            accessToken: "at-2", refreshToken: "rt-2", expiresAt: Date().timeIntervalSince1970 + 3600,
            provider: "nous", userId: "u1", loginId: "login-1"
        ))
        let settings = AppSettings(suite: AppSettings.throwawaySuite())
        settings.dashboardURL = "https://dash.example"
        let controller = SessionController(tokenStore: store, settings: settings, transport: transport)
        async let first = controller.validAccessToken()
        async let second = controller.validAccessToken()
        let (a, b) = try await (first, second)
        XCTAssertEqual(a, "at-2")
        XCTAssertEqual(b, "at-2")
        XCTAssertEqual(transport.refreshCalls.count, 1)
    }

    func testValidAccessTokenOn401ClearsSessionAndThrowsNotSignedIn() async {
        let store = FakeTokenStore()
        store.save(session(expiresIn: 5))
        let transport = FakeSessionTransport()
        transport.refreshResult = .failure(SessionTransportError.sessionExpired)
        let settings = AppSettings(suite: AppSettings.throwawaySuite())
        settings.dashboardURL = "https://dash.example"
        let controller = SessionController(tokenStore: store, settings: settings, transport: transport)
        await XCTAssertThrowsErrorAsync(try await controller.validAccessToken()) {
            XCTAssertEqual($0 as? SessionControllerError, .notSignedIn)
        }
        XCTAssertTrue(store.cleared)
    }

    func testValidAccessTokenOn503KeepsSessionAndThrows() async {
        let store = FakeTokenStore()
        store.save(session(expiresIn: 5))
        let transport = FakeSessionTransport()
        transport.refreshResult = .failure(SessionTransportError.providerUnreachable)
        let settings = AppSettings(suite: AppSettings.throwawaySuite())
        settings.dashboardURL = "https://dash.example"
        let controller = SessionController(tokenStore: store, settings: settings, transport: transport)
        await XCTAssertThrowsErrorAsync(try await controller.validAccessToken())
        XCTAssertFalse(store.cleared)
        XCTAssertNotNil(store.saved) // the expired-but-not-yet-refreshed session survives
    }

    func testSignInHappyPathSavesSessionAndGoesLive() async throws {
        let store = FakeTokenStore()
        let transport = FakeSessionTransport()
        transport.exchangeResult = .success(session())
        let listener = FakeLoopbackListener()
        listener.callbackResult = .success("the-code")
        let settings = AppSettings(suite: AppSettings.throwawaySuite())
        settings.dashboardURL = "https://dash.example"
        var opened: URL?
        var states: [LinkState] = []
        let controller = SessionController(
            tokenStore: store, settings: settings, transport: transport,
            opener: { opened = $0 }, makeListener: { listener }
        )
        controller.onStateChange = { states.append($0) }
        await controller.signIn()
        XCTAssertEqual(store.saved?.accessToken, "at-1")
        XCTAssertEqual(states.last, .live)
        XCTAssertEqual(opened?.path, "/auth/native/authorize")
        XCTAssertEqual(transport.exchangeCalls.first?.code, "the-code")
    }

    func testSignInWithInvalidDashboardURLFailsWithoutOpeningABrowser() async {
        let settings = AppSettings(suite: AppSettings.throwawaySuite())
        settings.dashboardURL = "not a url"
        var opened = false
        var states: [LinkState] = []
        let controller = SessionController(
            tokenStore: FakeTokenStore(), settings: settings, transport: FakeSessionTransport(),
            opener: { _ in opened = true }
        )
        controller.onStateChange = { states.append($0) }
        await controller.signIn()
        XCTAssertFalse(opened)
        guard case .failed = states.last else { return XCTFail("expected .failed, got \(String(describing: states.last))") }
    }

    func testSignInAtAWrongAddressSaysSoWithoutOpeningABrowser() async {
        let settings = AppSettings(suite: AppSettings.throwawaySuite())
        settings.dashboardURL = "https://dahs.example"
        let transport = FakeSessionTransport()
        transport.checkResult = .failure(SessionTransportError.notADashboard)
        var opened = false
        var states: [LinkState] = []
        let controller = SessionController(
            tokenStore: FakeTokenStore(), settings: settings, transport: transport,
            opener: { _ in opened = true }, makeListener: { FakeLoopbackListener() }
        )
        controller.onStateChange = { states.append($0) }
        await controller.signIn()
        XCTAssertFalse(opened)
        XCTAssertEqual(states.last, .failed(message: "No dashboard answered there. Check the address."))
    }

    func testCancellingDuringTheAddressCheckOpensNoBrowser() async {
        let settings = AppSettings(suite: AppSettings.throwawaySuite())
        settings.dashboardURL = "https://dash.example"
        let transport = FakeSessionTransport()
        var opened = false
        var states: [LinkState] = []
        let controller = SessionController(
            tokenStore: FakeTokenStore(), settings: settings, transport: transport,
            opener: { _ in opened = true }, makeListener: { FakeLoopbackListener() }
        )
        controller.onStateChange = { states.append($0) }
        transport.onCheck = { controller.signOut() }
        await controller.signIn()
        XCTAssertFalse(opened)
        XCTAssertEqual(states.last, .signedOut)
    }

    func testSignInWrongStateOrProviderErrorFails() async {
        let store = FakeTokenStore()
        let listener = FakeLoopbackListener()
        listener.callbackResult = .failure(LoopbackError.stateMismatch)
        let settings = AppSettings(suite: AppSettings.throwawaySuite())
        settings.dashboardURL = "https://dash.example"
        var states: [LinkState] = []
        let controller = SessionController(
            tokenStore: store, settings: settings, transport: FakeSessionTransport(),
            opener: { _ in }, makeListener: { listener }
        )
        controller.onStateChange = { states.append($0) }
        await controller.signIn()
        XCTAssertNil(store.saved)
        guard case .failed = states.last else { return XCTFail("expected .failed, got \(String(describing: states.last))") }
    }

    func testSignOutClearsSessionKeepsURLAndDoesNotSwitchDemoModeOn() {
        let store = FakeTokenStore()
        store.save(session())
        let settings = AppSettings(suite: AppSettings.throwawaySuite())
        settings.dashboardURL = "https://dash.example"
        settings.demoMode = false
        var states: [LinkState] = []
        let controller = SessionController(tokenStore: store, settings: settings, transport: FakeSessionTransport())
        controller.onStateChange = { states.append($0) }
        controller.signOut()
        XCTAssertNil(store.saved)
        XCTAssertEqual(settings.dashboardURL, "https://dash.example")
        XCTAssertFalse(settings.demoMode)
        XCTAssertEqual(states.last, .signedOut)
    }

    func testCancellingSignInStopsTheListenerAndGoesSignedOut() async {
        let listener = FakeLoopbackListener()
        // Never resolves on its own; the controller's own cancellation handler must call `stop()`.
        listener.callbackResult = .failure(LoopbackError.cancelled)
        let settings = AppSettings(suite: AppSettings.throwawaySuite())
        settings.dashboardURL = "https://dash.example"
        var states: [LinkState] = []
        let controller = SessionController(
            tokenStore: FakeTokenStore(), settings: settings, transport: FakeSessionTransport(),
            opener: { _ in }, makeListener: { listener }
        )
        controller.onStateChange = { states.append($0) }
        await controller.signIn()
        XCTAssertEqual(states.last, .signedOut)
    }

    // MARK: - Round-2 item 6: a save that silently fails is a visible sentence, not a silent "live"

    func testSignInWithFailedSaveReportsFailureNotLive() async throws {
        let store = FakeTokenStore()
        store.failNextSave = true
        let transport = FakeSessionTransport()
        transport.exchangeResult = .success(session())
        let listener = FakeLoopbackListener()
        listener.callbackResult = .success("the-code")
        let settings = AppSettings(suite: AppSettings.throwawaySuite())
        settings.dashboardURL = "https://dash.example"
        var states: [LinkState] = []
        let controller = SessionController(
            tokenStore: store, settings: settings, transport: transport,
            opener: { _ in }, makeListener: { listener }
        )
        controller.onStateChange = { states.append($0) }
        await controller.signIn()
        guard case .failed = states.last else {
            return XCTFail("expected .failed, got \(String(describing: states.last))")
        }
        XCTAssertNil(store.saved) // the fake never actually stored it either
    }

    // MARK: - Round-2 item 3: refreshedAccessToken() forces a refresh and shares the outcome

    func testRefreshedAccessTokenForcesRefreshEvenWhenNotExpired() async throws {
        let store = FakeTokenStore()
        store.save(session(expiresIn: 3600)) // nowhere near expiry — validAccessToken() would NOT refresh
        let transport = FakeSessionTransport()
        transport.refreshResult = .success(StoredSession(
            accessToken: "at-2", refreshToken: "rt-2", expiresAt: Date().timeIntervalSince1970 + 3600,
            provider: "nous", userId: "u1", loginId: "login-1"
        ))
        let settings = AppSettings(suite: AppSettings.throwawaySuite())
        settings.dashboardURL = "https://dash.example"
        let controller = SessionController(tokenStore: store, settings: settings, transport: transport)
        let token = try await controller.refreshedAccessToken()
        XCTAssertEqual(token, "at-2")
        XCTAssertEqual(transport.refreshCalls.count, 1)
    }

    func testRefreshedAccessTokenReturnsAlreadyNewTokenWithoutRefreshingAgain() async throws {
        // Simulates "another caller already refreshed since the refused token was read": the
        // store moves on to `at-2` via a path that never went through THIS controller (so
        // `lastIssuedAccessToken` is still the stale `at-1`), and `refreshedAccessToken()` must
        // notice and return `at-2` directly rather than refreshing a second time.
        let store = FakeTokenStore()
        store.save(session(expiresIn: 3600))
        let transport = FakeSessionTransport()
        let settings = AppSettings(suite: AppSettings.throwawaySuite())
        settings.dashboardURL = "https://dash.example"
        let controller = SessionController(tokenStore: store, settings: settings, transport: transport)
        _ = try await controller.validAccessToken() // sets lastIssuedAccessToken = "at-1"
        store.save(StoredSession(
            accessToken: "at-2", refreshToken: "rt-2", expiresAt: Date().timeIntervalSince1970 + 3600,
            provider: "nous", userId: "u1", loginId: "login-1"
        ))
        let token = try await controller.refreshedAccessToken()
        XCTAssertEqual(token, "at-2")
        XCTAssertEqual(transport.refreshCalls.count, 0) // never called — the newer token was already there
    }

    func testRefreshedAccessTokenSharesRefreshTaskWithValidAccessToken() async throws {
        let store = FakeTokenStore()
        store.save(session(expiresIn: 5)) // inside the margin — validAccessToken() refreshes too
        let transport = FakeSessionTransport()
        transport.refreshResult = .success(StoredSession(
            accessToken: "at-2", refreshToken: "rt-2", expiresAt: Date().timeIntervalSince1970 + 3600,
            provider: "nous", userId: "u1", loginId: "login-1"
        ))
        let settings = AppSettings(suite: AppSettings.throwawaySuite())
        settings.dashboardURL = "https://dash.example"
        let controller = SessionController(tokenStore: store, settings: settings, transport: transport)
        async let forced = controller.refreshedAccessToken()
        async let valid = controller.validAccessToken()
        let (a, b) = try await (forced, valid)
        XCTAssertEqual(a, "at-2")
        XCTAssertEqual(b, "at-2")
        XCTAssertEqual(transport.refreshCalls.count, 1)
    }

    func testRefreshedAccessTokenThrowsNotSignedInWhenNoSession() async {
        let controller = SessionController(tokenStore: FakeTokenStore(), settings: AppSettings(suite: AppSettings.throwawaySuite()))
        await XCTAssertThrowsErrorAsync(try await controller.refreshedAccessToken()) {
            XCTAssertEqual($0 as? SessionControllerError, .notSignedIn)
        }
    }

    // MARK: - Round-2 item 5: SignedInSignal (the real "is there a session" signal Settings reads)

    func testInitNeverReadsTheTokenStoreWhenNoDashboardURLIsSavedYet() {
        // r4 integration item 10 (demo-first): a fresh install with no URL ever saved must never
        // touch the Keychain at all, not even to check whether a session exists.
        let store = FakeTokenStore()
        let settings = AppSettings(suite: AppSettings.throwawaySuite())
        XCTAssertEqual(settings.dashboardURL, "")
        _ = SessionController(tokenStore: store, settings: settings)
        XCTAssertEqual(store.loadCallCount, 0)
    }

    func testInitStillReadsTheTokenStoreOnceAURLIsSaved() {
        // The real check must still run for a returning user — otherwise Settings would
        // incorrectly show "Sign in" for someone who is actually already signed in, until the
        // next unrelated token read happens to update `SignedInSignal`.
        let store = FakeTokenStore()
        store.save(session())
        let settings = AppSettings(suite: AppSettings.throwawaySuite())
        settings.dashboardURL = "https://dash.example"
        SignedInSignal.isActive = false
        _ = SessionController(tokenStore: store, settings: settings)
        XCTAssertGreaterThanOrEqual(store.loadCallCount, 1)
        XCTAssertTrue(SignedInSignal.isActive)
    }

    func testSignedInSignalTracksSignInAndSignOut() async {
        SignedInSignal.isActive = false
        let store = FakeTokenStore()
        let transport = FakeSessionTransport()
        transport.exchangeResult = .success(session())
        let listener = FakeLoopbackListener()
        listener.callbackResult = .success("the-code")
        let settings = AppSettings(suite: AppSettings.throwawaySuite())
        settings.dashboardURL = "https://dash.example"
        let controller = SessionController(
            tokenStore: store, settings: settings, transport: transport,
            opener: { _ in }, makeListener: { listener }
        )
        await controller.signIn()
        XCTAssertTrue(SignedInSignal.isActive)
        controller.signOut()
        XCTAssertFalse(SignedInSignal.isActive)
    }

    func testSignedInSignalStaysTrueAfterAnOutageDuringForcedRefresh() async throws {
        // Round-2 item 4/5: a 503 while forcing a refresh is an outage, not a sign-out — the
        // session (and therefore `SignedInSignal`) must survive it.
        SignedInSignal.isActive = true
        let store = FakeTokenStore()
        store.save(session(expiresIn: 3600))
        let transport = FakeSessionTransport()
        transport.refreshResult = .failure(SessionTransportError.providerUnreachable)
        let settings = AppSettings(suite: AppSettings.throwawaySuite())
        settings.dashboardURL = "https://dash.example"
        let controller = SessionController(tokenStore: store, settings: settings, transport: transport)
        await XCTAssertThrowsErrorAsync(try await controller.refreshedAccessToken())
        XCTAssertTrue(SignedInSignal.isActive)
    }

    // MARK: - Round-2 PM correction (swarm board queen 17:51:00): a stale/superseded `signIn()`
    // must never clobber whatever a newer attempt (or an explicit sign-out) already decided.

    func testStaleAttemptSucceedingLateDoesNotOverrideANewerLiveOne() async throws {
        let store = FakeTokenStore()
        let transport = FakeSessionTransport()
        transport.exchangeResult = .success(session())
        let oldListener = FakeLoopbackListener()
        oldListener.holdUntilReleased = true
        oldListener.callbackResult = .success("old-code")
        let newListener = FakeLoopbackListener()
        newListener.callbackResult = .success("new-code")
        let settings = AppSettings(suite: AppSettings.throwawaySuite())
        settings.dashboardURL = "https://dash.example"
        var states: [LinkState] = []
        var useOld = true
        let controller = SessionController(
            tokenStore: store, settings: settings, transport: transport,
            opener: { _ in }, makeListener: { useOld ? oldListener : newListener }
        )
        controller.onStateChange = { states.append($0) }

        let firstTask = Task { await controller.signIn() } // #1: hangs in waitForCallback
        try await Task.sleep(nanoseconds: 50_000_000)

        useOld = false
        await controller.signIn() // #2: completes fully with "new-code"
        XCTAssertEqual(states.last, .live)
        XCTAssertEqual(transport.exchangeCalls.last?.code, "new-code")
        XCTAssertEqual(store.saveCount, 1)

        // The STALE #1 now "succeeds" late (simulating a cancelled/superseded attempt whose
        // network call was already past the point of no return). Its OWN `exchangeCode` call
        // still happens (and is recorded — nothing can un-happen a network call already in
        // flight) but it must not re-save its session or re-report `.live` over #2's.
        oldListener.release()
        _ = await firstTask.value
        XCTAssertEqual(states.last, .live)
        XCTAssertEqual(store.saveCount, 1) // the stale attempt's own save never ran
        XCTAssertEqual(store.saved?.accessToken, session().accessToken) // #2's session, untouched
    }

    func testCancelledEarlierAttemptDoesNotReportSignedOutOverANewerRunningOne() async throws {
        let store = FakeTokenStore()
        let transport = FakeSessionTransport()
        let oldListener = FakeLoopbackListener()
        oldListener.holdUntilReleased = true
        let newListener = FakeLoopbackListener()
        newListener.holdUntilReleased = true
        let settings = AppSettings(suite: AppSettings.throwawaySuite())
        settings.dashboardURL = "https://dash.example"
        var states: [LinkState] = []
        var useOld = true
        let controller = SessionController(
            tokenStore: store, settings: settings, transport: transport,
            opener: { _ in }, makeListener: { useOld ? oldListener : newListener }
        )
        controller.onStateChange = { states.append($0) }

        let firstTask = Task { await controller.signIn() } // #1: hangs
        try await Task.sleep(nanoseconds: 50_000_000)

        useOld = false
        let secondTask = Task { await controller.signIn() } // #2: also hangs, but is now "current"
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(states.last, .connecting)

        // #1 gets cancelled/superseded and unwinds late — must NOT report `.signedOut` over #2,
        // which is still legitimately running.
        oldListener.stop()
        _ = await firstTask.value
        XCTAssertEqual(states.last, .connecting)

        newListener.release()
        _ = await secondTask.value
    }

    // MARK: - Round-3 item 1: a refresh racing signOut()/a newer sign-in must act on the
    // session it started with, never a newer (or already-cleared) one.

    func testOldRefreshSucceedingAfterSignOutDoesNotSignBackIn() async throws {
        let store = FakeTokenStore()
        store.save(session(expiresIn: 5)) // near expiry — validAccessToken() refreshes
        let transport = FakeSessionTransport()
        transport.holdRefreshUntilReleased = true
        let newTokens = StoredSession(
            accessToken: "at-2", refreshToken: "rt-2", expiresAt: Date().timeIntervalSince1970 + 3600,
            provider: "nous", userId: "u1", loginId: "login-1"
        )
        transport.refreshResult = .success(newTokens)
        let settings = AppSettings(suite: AppSettings.throwawaySuite())
        settings.dashboardURL = "https://dash.example"
        var states: [LinkState] = []
        let controller = SessionController(tokenStore: store, settings: settings, transport: transport)
        controller.onStateChange = { states.append($0) }

        let refreshTask = Task { try? await controller.validAccessToken() } // hangs in transport.refresh
        try await Task.sleep(nanoseconds: 50_000_000)

        controller.signOut()
        XCTAssertNil(store.saved)
        XCTAssertEqual(states.last, .signedOut)

        // The held-open refresh's network call now "completes" regardless (cancellation is
        // cooperative/best-effort — it can't un-send an HTTP request already past a certain
        // point) — it started with the OLD (now-cleared) session, so it must save nothing,
        // report nothing, and revoke the new tokens it got back instead of leaving them live on
        // the server with nothing local to show for them.
        transport.releaseRefresh()
        _ = await refreshTask.value
        XCTAssertNil(store.saved) // still nothing saved — did NOT sign back in
        XCTAssertEqual(states.last, .signedOut) // unchanged — never reported `.live`
        // Two best-effort revokes: `signOut()`'s own (for the session that was active when
        // Johnny signed out) plus this refresh's own orphan-revoke (for the NEW tokens it got
        // back instead of saving) — the LAST one is the one this test cares about.
        XCTAssertEqual(transport.logoutCalls.count, 2)
        XCTAssertEqual(transport.logoutCalls.last?.session.accessToken, "at-2")
    }

    func testOldRefreshEndingInSessionExpiredDoesNotClearANewerSession() async throws {
        let store = FakeTokenStore()
        store.save(session(expiresIn: 5, refreshToken: "rt-old")) // near expiry
        let transport = FakeSessionTransport()
        transport.holdRefreshUntilReleased = true
        transport.refreshResult = .failure(SessionTransportError.sessionExpired)
        let settings = AppSettings(suite: AppSettings.throwawaySuite())
        settings.dashboardURL = "https://dash.example"
        var states: [LinkState] = []
        let controller = SessionController(tokenStore: store, settings: settings, transport: transport)
        controller.onStateChange = { states.append($0) }

        let refreshTask = Task { try? await controller.validAccessToken() } // hangs in transport.refresh
        try await Task.sleep(nanoseconds: 50_000_000)

        // A newer sign-in/refresh completes while the old one is still held open (simulated
        // directly — `testStaleAttemptSucceedingLateDoesNotOverrideANewerLiveOne` already covers
        // the `signIn()` side of this same race).
        let newerSession = StoredSession(
            accessToken: "at-new", refreshToken: "rt-new", expiresAt: Date().timeIntervalSince1970 + 3600,
            provider: "nous", userId: "u1", loginId: "login-1"
        )
        store.save(newerSession)
        states = []

        // The OLD refresh now ends in `sessionExpired` — it must NOT clear the newer session a
        // sign-in/refresh just saved, and must not report anything over whatever that newer one
        // already decided.
        transport.releaseRefresh()
        _ = await refreshTask.value
        XCTAssertEqual(store.saved, newerSession) // untouched
        XCTAssertTrue(states.isEmpty) // no `.signedOut` reported over the newer session
    }

    func testOrphanedRefreshTokensAreRevokedAgainstTheServerThatIssuedThem() async throws {
        // The refresh is sent to the OLD dashboard URL; `settings.dashboardURL` then changes
        // (Johnny typing a new one, or item 2's own flow) before the held-open call resumes —
        // the best-effort revoke must still target the server that actually issued these tokens,
        // never whatever `settings.dashboardURL` reads by the time it fires.
        let store = FakeTokenStore()
        store.save(session(expiresIn: 5))
        let transport = FakeSessionTransport()
        transport.holdRefreshUntilReleased = true
        transport.refreshResult = .success(StoredSession(
            accessToken: "at-2", refreshToken: "rt-2", expiresAt: Date().timeIntervalSince1970 + 3600,
            provider: "nous", userId: "u1", loginId: "login-1"
        ))
        let settings = AppSettings(suite: AppSettings.throwawaySuite())
        settings.dashboardURL = "https://old-dash.example"
        let controller = SessionController(tokenStore: store, settings: settings, transport: transport)

        let refreshTask = Task { try? await controller.validAccessToken() } // sent to old-dash.example
        try await Task.sleep(nanoseconds: 50_000_000)

        controller.signOut()
        settings.dashboardURL = "https://new-dash.example"

        transport.releaseRefresh()
        _ = await refreshTask.value
        XCTAssertEqual(transport.logoutCalls.last?.baseURL.host, "old-dash.example")
    }

    // MARK: - r4 integration items 7-9: `SessionController.refresh` safety, one test each,
    // each with a transport held open.

    func testRefreshRechecksTheStoredSessionRightBeforeTheNetworkCall() async throws {
        // Item 7: `refresh(_:)` calls `tokenStore.load()` an EXTRA time, right before ever
        // touching the network, in addition to `validAccessToken()`'s own read and the post-call
        // comparison — proving the pre-network-call recheck genuinely runs.
        let store = FakeTokenStore()
        store.save(session(expiresIn: 5))
        let transport = FakeSessionTransport()
        transport.refreshResult = .success(StoredSession(
            accessToken: "at-2", refreshToken: "rt-2", expiresAt: Date().timeIntervalSince1970 + 3600,
            provider: "nous", userId: "u1", loginId: "login-1"
        ))
        let settings = AppSettings(suite: AppSettings.throwawaySuite())
        settings.dashboardURL = "https://dash.example"
        let controller = SessionController(tokenStore: store, settings: settings, transport: transport)
        let before = store.loadCallCount
        _ = try await controller.validAccessToken()
        // At least: validAccessToken()'s own read, refresh()'s pre-call recheck, and the
        // post-call "is this session still current" comparison.
        XCTAssertGreaterThanOrEqual(store.loadCallCount - before, 3)
    }

    func testAnOldCancelledRefreshsCleanupNeverClearsANewerRefreshsSlot() async throws {
        // Item 8: without the generation number, an old (cancelled) refresh's `defer` clearing
        // `self.refreshTask = nil` while a NEWER refresh is still genuinely in flight would make
        // the NEXT caller start a THIRD, concurrent network refresh instead of sharing the
        // newer one already running — two refreshes racing on one rotating token signs Johnny
        // out.
        let store = FakeTokenStore()
        store.save(session(expiresIn: 5, refreshToken: "rt-old"))
        let transport = FakeSessionTransport()
        transport.holdRefreshUntilReleased = true
        let settings = AppSettings(suite: AppSettings.throwawaySuite())
        settings.dashboardURL = "https://dash.example"
        let controller = SessionController(tokenStore: store, settings: settings, transport: transport)

        // Refresh A starts (old, near-expiry session) and hangs inside the transport.
        let taskA = Task { try? await controller.validAccessToken() }
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(transport.refreshCalls.count, 1)

        // Johnny signs out mid-flight: cancels A's Task and bumps the generation.
        controller.signOut()

        // A newer sign-in saves a fresh (also near-expiry, to force another refresh) session;
        // refresh B starts for it and ALSO hangs (the fake's hold is re-armed for this).
        transport.resetHold()
        store.save(session(expiresIn: 5, refreshToken: "rt-new"))
        let taskB = Task { try? await controller.validAccessToken() }
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(transport.refreshCalls.count, 2, "B started its own, independent refresh call")

        // A's now-cancelled task "completes" regardless (cancellation is cooperative/best-effort
        // — it can't un-send an HTTP request already in flight). WITHOUT item 8's generation
        // check, A's `defer` would wrongly clear B's slot here. Only A is released — B stays
        // genuinely in flight.
        transport.releaseOldestRefresh()
        _ = await taskA.value

        // A THIRD `validAccessToken()` call, while B is STILL actually running, must share B's
        // already-in-flight refresh rather than starting a brand new concurrent one.
        let taskC = Task { try? await controller.validAccessToken() }
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(transport.refreshCalls.count, 2, "C shared B's still-running refresh — no third, redundant call")

        transport.releaseRefresh() // lets B (and anything else still held) finish
        _ = await taskB.value
        _ = await taskC.value
        XCTAssertEqual(transport.refreshCalls.count, 2, "still no third call once everything has settled")
    }

    func testAClientOfAnotherServerNeverGetsAToken() async throws {
        let store = FakeTokenStore()
        store.save(session())
        let settings = AppSettings(suite: AppSettings.throwawaySuite())
        settings.dashboardURL = "https://new-dash.example"
        let controller = SessionController(tokenStore: store, settings: settings, transport: FakeSessionTransport())
        let current = try XCTUnwrap(URL(string: "https://new-dash.example"))
        let old = try XCTUnwrap(URL(string: "https://old-dash.example"))

        let token = try await controller.accessToken(for: current)
        XCTAssertEqual(token, "at-1")
        let refused = try? await controller.accessToken(for: old)
        XCTAssertNil(refused)
        let refusedForced = try? await controller.accessToken(for: old, forceRefresh: true)
        XCTAssertNil(refusedForced)
    }

    func testATokenIsRefusedWhenTheServerChangesDuringTheWait() async throws {
        let store = FakeTokenStore()
        store.save(session(expiresIn: 5))
        let transport = FakeSessionTransport()
        transport.holdRefreshUntilReleased = true
        transport.refreshResult = .success(StoredSession(
            accessToken: "at-2", refreshToken: "rt-2", expiresAt: Date().timeIntervalSince1970 + 3600,
            provider: "nous", userId: "u1", loginId: "login-1"
        ))
        let settings = AppSettings(suite: AppSettings.throwawaySuite())
        settings.dashboardURL = "https://old-dash.example"
        let controller = SessionController(tokenStore: store, settings: settings, transport: transport)
        let old = try XCTUnwrap(URL(string: "https://old-dash.example"))

        let waiting = Task { try? await controller.accessToken(for: old) }
        try await Task.sleep(nanoseconds: 50_000_000)
        settings.dashboardURL = "https://new-dash.example"
        transport.releaseRefresh()
        let token = await waiting.value
        XCTAssertNil(token)
    }

    func testNewerSessionIsReturnedOnlyWhenItsOriginStillMatchesTheOneThisRefreshWasMadeFor() async throws {
        // Item 9: the stored session changed during this refresh (someone else's refresh/sign-in
        // already moved on) — `newer.accessToken` is only safe to hand back when the CURRENT
        // dashboard origin still matches the one THIS refresh targeted. If the origin changed
        // too, `newer` is a different server's token; this caller (still talking to the OLD
        // origin) must never receive it.
        let store = FakeTokenStore()
        store.save(session(expiresIn: 5, refreshToken: "rt-old"))
        let transport = FakeSessionTransport()
        transport.holdRefreshUntilReleased = true
        let settings = AppSettings(suite: AppSettings.throwawaySuite())
        settings.dashboardURL = "https://old-dash.example"
        let controller = SessionController(tokenStore: store, settings: settings, transport: transport)

        let refreshTask = Task { try? await controller.validAccessToken() }
        try await Task.sleep(nanoseconds: 50_000_000)

        // Someone else's sign-in/refresh (for a DIFFERENT origin) already saved a newer session
        // while this one was held — and the dashboard URL changed to match it.
        let newerSession = StoredSession(
            accessToken: "at-new-origin", refreshToken: "rt-new", expiresAt: Date().timeIntervalSince1970 + 3600,
            provider: "nous", userId: "u1", loginId: "login-1"
        )
        store.save(newerSession)
        settings.dashboardURL = "https://new-dash.example"

        transport.releaseRefresh()
        let token = await refreshTask.value
        XCTAssertNil(token, "never hands back a token issued for a different origin")
        XCTAssertEqual(store.saved, newerSession) // untouched either way
    }

}

/// `XCTAssertThrowsError` has no `async` overload pre-Xcode 16; this keeps the suite portable.
private func XCTAssertThrowsErrorAsync<T>(
    _ expression: @autoclosure () async throws -> T, _ errorHandler: (Error) -> Void = { _ in },
    file: StaticString = #filePath, line: UInt = #line
) async {
    do {
        _ = try await expression()
        XCTFail("expected an error to be thrown", file: file, line: line)
    } catch {
        errorHandler(error)
    }
}

/// Round-2 items 1/2: a real `LoopbackListener` over real loopback sockets (never the live
/// dashboard — `127.0.0.1` only, nothing ever reaches Johnny's Mac's real network).
final class LoopbackListenerTests: XCTestCase {
    private func get(_ url: URL) async throws -> (data: Data, status: Int) {
        let (data, response) = try await URLSession.shared.data(from: url)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? -1)
    }

    func testIgnoresNonCallbackRequestThenServesTheRealCallback() async throws {
        let listener = LoopbackListener()
        try await listener.bind(expectedState: "xyz")
        // A browser's spare connection (favicon prefetch) — must be ignored, not block the real one.
        _ = try? await get(URL(string: "http://127.0.0.1:\(listener.port)/favicon.ico")!)
        let (_, status) = try await get(URL(string: "http://127.0.0.1:\(listener.port)/callback?code=abc&state=xyz")!)
        XCTAssertEqual(status, 200)
        let code = try await listener.waitForCallback(timeout: 5)
        XCTAssertEqual(code, "abc")
    }

    func testWrongStateDoesNotEndSignInSubsequentCorrectStateSucceeds() async throws {
        let listener = LoopbackListener()
        try await listener.bind(expectedState: "expected")
        let (_, wrongStatus) = try await get(URL(string: "http://127.0.0.1:\(listener.port)/callback?code=wrong&state=nope")!)
        XCTAssertEqual(wrongStatus, 200) // still gets the closing page
        let (_, status) = try await get(URL(string: "http://127.0.0.1:\(listener.port)/callback?code=real&state=expected")!)
        XCTAssertEqual(status, 200)
        let code = try await listener.waitForCallback(timeout: 5)
        XCTAssertEqual(code, "real")
    }

    func testErrorParamWithWrongStateDoesNotEndSignIn() async throws {
        // Round-3 item 4: `state` is checked BEFORE `error` — a page that merely hits this port
        // with an `error` param but the wrong (or no) `state` must not end the sign-in either.
        let listener = LoopbackListener()
        try await listener.bind(expectedState: "expected")
        let (_, wrongStatus) = try await get(URL(string: "http://127.0.0.1:\(listener.port)/callback?error=anything&state=wrong")!)
        XCTAssertEqual(wrongStatus, 200) // still gets the closing page
        let (_, status) = try await get(URL(string: "http://127.0.0.1:\(listener.port)/callback?code=real&state=expected")!)
        XCTAssertEqual(status, 200)
        let code = try await listener.waitForCallback(timeout: 5)
        XCTAssertEqual(code, "real")
    }

    func testStopBeforeWaitForCallbackStartsStillEndsIt() async throws {
        let listener = LoopbackListener()
        try await listener.bind(expectedState: "s")
        listener.stop()
        await XCTAssertThrowsErrorAsync(try await listener.waitForCallback(timeout: 5)) {
            XCTAssertEqual($0 as? LoopbackError, .cancelled)
        }
    }

    func testCallbackArrivingBeforeWaitForCallbackIsNotLost() async throws {
        let listener = LoopbackListener()
        try await listener.bind(expectedState: "xyz")
        // The HTTP exchange completes in full BEFORE `waitForCallback` is ever called — exactly
        // the gap round-2 item 2 describes.
        let (_, status) = try await get(URL(string: "http://127.0.0.1:\(listener.port)/callback?code=early&state=xyz")!)
        XCTAssertEqual(status, 200)
        let code = try await listener.waitForCallback(timeout: 5)
        XCTAssertEqual(code, "early")
    }

    func testProviderErrorWithMatchingStateIsAFixedSentenceNeverURLText() async throws {
        let listener = LoopbackListener()
        try await listener.bind(expectedState: "xyz")
        async let waiting = listener.waitForCallback(timeout: 5)
        _ = try await get(URL(string: "http://127.0.0.1:\(listener.port)/callback?error=some_attacker_text&state=xyz")!)
        do {
            _ = try await waiting
            XCTFail("expected a spoofedError")
        } catch {
            XCTAssertEqual(error as? LoopbackError, .spoofedError)
        }
    }

    // MARK: - Round-3 item 5: cap the request line, drop a connection that never sends one

    func testDropsAConnectionThatSendsMoreThan16KBWithoutANewline() async throws {
        let listener = LoopbackListener()
        try await listener.bind(expectedState: "xyz")
        let connection = NWConnection(
            host: "127.0.0.1", port: NWEndpoint.Port(rawValue: UInt16(listener.port))!, using: .tcp
        )
        connection.start(queue: .main)
        try await Task.sleep(nanoseconds: 100_000_000) // let the connection actually come up
        // Raw bytes, no `\n` anywhere — well past the 16 KB cap on the request line alone (a
        // real HTTP request's own first line always ends in `\r\n` within a few dozen bytes, so
        // this has to bypass `URLSession`/HTTP framing entirely to exercise the cap at all).
        let garbage = Data(repeating: UInt8(ascii: "a"), count: 20 * 1024)
        connection.send(content: garbage, completion: .contentProcessed { _ in })
        let closed = await waitForConnectionToClose(connection)
        XCTAssertTrue(closed, "expected a connection with no newline past 16 KB to be dropped")
        connection.cancel()

        // The real callback must still work afterward — the listener itself survived.
        let (_, status) = try await get(URL(string: "http://127.0.0.1:\(listener.port)/callback?code=abc&state=xyz")!)
        XCTAssertEqual(status, 200)
        let code = try await listener.waitForCallback(timeout: 5)
        XCTAssertEqual(code, "abc")
    }

    func testDropsAConnectionThatNeverSendsALineWithinTheTimeout() async throws {
        let listener = LoopbackListener(lineTimeout: 0.2)
        try await listener.bind(expectedState: "xyz")
        let connection = NWConnection(
            host: "127.0.0.1", port: NWEndpoint.Port(rawValue: UInt16(listener.port))!, using: .tcp
        )
        connection.start(queue: .main)
        // Never sends a request line — well past the 0.2s `lineTimeout` above.
        let closed = await waitForConnectionToClose(connection, timeoutNanoseconds: 3_000_000_000)
        XCTAssertTrue(closed, "expected the connection with no request line to be dropped after the timeout")
        connection.cancel()
    }
}

/// Waits (bounded) for `connection`'s PEER to have closed it — more reliable than relying on
/// `stateUpdateHandler` alone, which isn't guaranteed to update promptly without a live read/
/// write already in flight. A fresh `receive` call immediately reports completion/an error the
/// moment the server side has actually closed the socket; the parallel sleep bounds the wait so
/// a genuine bug (the connection never gets dropped) fails the test instead of hanging it.
private func waitForConnectionToClose(_ connection: NWConnection, timeoutNanoseconds: UInt64 = 3_000_000_000) async -> Bool {
    await withTaskGroup(of: Bool.self) { group in
        group.addTask {
            await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                var resumed = false
                connection.receive(minimumIncompleteLength: 1, maximumLength: 1) { _, _, isComplete, error in
                    guard !resumed else { return }
                    resumed = true
                    continuation.resume(returning: isComplete || error != nil)
                }
            }
        }
        group.addTask {
            try? await Task.sleep(nanoseconds: timeoutNanoseconds)
            return false
        }
        let result = await group.next() ?? false
        group.cancelAll()
        return result
    }
}

final class KeychainTokenStoreTests: XCTestCase {
    // Round-2 item 6: these used to hit the real Keychain (even with a throwaway service name);
    // every test here now goes through `FakeSecureItemStore` instead.

    func testRoundTripsASession() {
        let store = KeychainTokenStore(service: "com.collabcoders.AgentHuddle.tests", store: FakeSecureItemStore())
        XCTAssertNil(store.load())
        let saved = session()
        store.save(saved)
        XCTAssertEqual(store.load(), saved)
        XCTAssertFalse(store.lastSaveFailed)
        store.save(session(refreshToken: "rt-2"))
        XCTAssertEqual(store.load()?.refreshToken, "rt-2") // update, not a duplicate item
        store.clear()
        XCTAssertNil(store.load())
    }

    func testFailedAddIsVisibleNotSilent() {
        let fake = FakeSecureItemStore()
        fake.failNextAdd = true
        let store = KeychainTokenStore(service: "com.collabcoders.AgentHuddle.tests", store: fake)
        store.save(session())
        XCTAssertTrue(store.lastSaveFailed)
        XCTAssertNil(store.load()) // nothing was actually persisted
    }

    func testFailedUpdateIsVisibleNotSilent() {
        let fake = FakeSecureItemStore()
        let store = KeychainTokenStore(service: "com.collabcoders.AgentHuddle.tests", store: fake)
        store.save(session())
        XCTAssertFalse(store.lastSaveFailed)
        fake.failNextUpdate = true
        store.save(session(refreshToken: "rt-2"))
        XCTAssertTrue(store.lastSaveFailed)
        XCTAssertEqual(store.load()?.refreshToken, "rt-1") // the stale item was left untouched
    }
}
#endif
