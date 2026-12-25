import Foundation

/// The seam the auth lane needs (round-2 item C): drives sign-in/sign-out end to end and tells
/// `HuddleStore` (via `onStateChange`) what `LinkState` to show. `UI/Settings/SettingsScreen.swift`
/// and the app delegate both call this, never `Core/Auth`/`App/Auth` internals directly. No-op
/// stub bodies: the auth lane wires the real PKCE flow (`Core/Auth/PKCE.swift`,
/// `App/Auth/LoopbackListener.swift`, `App/Auth/BrowserOpener.swift`) and token refresh here.
@MainActor
final class SessionController {
    private let tokenStore: TokenStore
    private let settings: AppSettings

    /// Called whenever sign-in state changes (signed in / out / failed), so the app delegate can
    /// update `HuddleStore.linkState` without this file depending on `HuddleStore`.
    var onStateChange: (LinkState) -> Void = { _ in }

    init(tokenStore: TokenStore, settings: AppSettings) {
        self.tokenStore = tokenStore
        self.settings = settings
    }

    /// Opens the system browser at `/auth/native/authorize` (PKCE + state), then waits on the
    /// loopback listener for the callback. No-op stub.
    func signIn() async {
        onStateChange(.failed(message: "Sign-in not implemented yet"))
    }

    /// Clears the Keychain session and tells the dashboard URL to go back to demo mode.
    func signOut() {
        tokenStore.clear()
        settings.demoMode = true
        onStateChange(.signedOut)
    }

    /// The access token to use right now — refreshing first if it's near expiry
    /// (`StoredSession.isExpired`). Throws when there is no valid session (`FeedClient` and
    /// `AnswerSocket` both go through this, never read the Keychain directly).
    func validAccessToken() async throws -> String {
        guard let session = tokenStore.load(), !session.isExpired(now: Date().timeIntervalSince1970) else {
            throw SessionControllerError.notSignedIn
        }
        return session.accessToken
    }
}

enum SessionControllerError: Error, Equatable, Sendable {
    case notSignedIn
}
