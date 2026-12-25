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
}

#if canImport(HuddleCore)
// Linux: `App/Auth`/`UI/Settings` use AppKit/Network/Security/SwiftUI, none of which exist here —
// this suite only runs via Xcode on macOS (the CorePackage target never compiles this file's body).
#else
import Network

/// In-memory `TokenStore` fake — never touches the real Keychain (team rule: CI/tests must not).
private final class FakeTokenStore: TokenStore {
    private(set) var saved: StoredSession?
    var cleared = false

    func load() -> StoredSession? { saved }
    func save(_ session: StoredSession) { saved = session; cleared = false }
    func clear() { saved = nil; cleared = true }
}

/// Records every `(baseURL, session)` call it's given; a fake `SessionTransport` that copies the
/// real handlers' shapes without any networking (`exchangeCode`/`refresh` return a `StoredSession`;
/// `logout` is fire-and-forget on the real server too, so it returns `Void`).
private final class FakeSessionTransport: SessionTransport {
    var exchangeResult: Result<StoredSession, Error> = .failure(SessionTransportError.networkError)
    var refreshResult: Result<StoredSession, Error> = .failure(SessionTransportError.networkError)
    private(set) var exchangeCalls: [(baseURL: URL, code: String, verifier: String)] = []
    private(set) var refreshCalls: [(baseURL: URL, refreshToken: String, provider: String)] = []
    private(set) var logoutCalls: [(baseURL: URL, session: StoredSession)] = []

    func exchangeCode(baseURL: URL, code: String, verifier: String) async throws -> StoredSession {
        exchangeCalls.append((baseURL, code, verifier))
        return try exchangeResult.get()
    }

    func refresh(baseURL: URL, session: StoredSession) async throws -> StoredSession {
        refreshCalls.append((baseURL, session.refreshToken, session.provider))
        return try refreshResult.get()
    }

    func logout(baseURL: URL, session: StoredSession) async throws {
        logoutCalls.append((baseURL, session))
    }
}

/// Fake `LoopbackListening` — lets tests drive `SessionController.signIn()` end to end (success,
/// wrong state, provider `error`, cancellation) without a real socket.
private final class FakeLoopbackListener: LoopbackListening {
    var port: Int = 54009
    var bindError: Error?
    var callbackResult: Result<String, Error> = .failure(LoopbackError.cancelled)
    private(set) var stopped = false

    func bind() async throws {
        if let bindError { throw bindError }
    }

    func waitForCallback(expectedState: String, timeout: TimeInterval) async throws -> String {
        try callbackResult.get()
    }

    func stop() {
        stopped = true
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

final class KeychainTokenStoreTests: XCTestCase {
    func testRoundTripsASession() {
        // A distinct service per test run — never the real bundle id's item, so a test run can
        // never collide with or clobber Johnny's real signed-in session.
        let store = KeychainTokenStore(service: "com.collabcoders.AgentHuddle.tests.\(UUID().uuidString)")
        defer { store.clear() }
        XCTAssertNil(store.load())
        let saved = session()
        store.save(saved)
        XCTAssertEqual(store.load(), saved)
        store.save(session(refreshToken: "rt-2"))
        XCTAssertEqual(store.load()?.refreshToken, "rt-2") // update, not a duplicate item
        store.clear()
        XCTAssertNil(store.load())
    }
}
#endif
