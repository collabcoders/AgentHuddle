import Foundation

/// The state of the app's connection to the VPS feed (D12: nothing silent — every state here
/// has a visible line + one button in the panel, built by the shell/feed lanes).
public enum LinkState: Codable, Equatable, Sendable {
    /// Showing `DemoTeam` data; no network calls are made.
    case demo
    /// No valid tokens (first run, or `TokenStore.clear()` was called) — Settings shows "Sign in".
    case signedOut
    /// Sign-in or the first feed fetch is in flight.
    case connecting
    /// A feed fetch succeeded recently (within the staleness window).
    case live
    /// The last successful fetch is older than the staleness window; `since` is its epoch
    /// seconds so the panel can show "stale for Ns".
    case stale(since: Double)
    /// The last fetch attempt failed (network error, expired/revoked token, plugin error);
    /// `message` is shown verbatim next to "Retry".
    case failed(message: String)
}
