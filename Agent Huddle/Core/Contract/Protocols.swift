import Foundation

/// Anything that can produce a `HuddleFeed`: the real feed client (`Core/Feed`) or `DemoTeam`.
public protocol FeedSource: Sendable {
    func fetch() async throws -> HuddleFeed
}

/// Sends an answer for one request back to wherever it needs to go (the gateway's `/api/ws`,
/// `Core/Answer`/`App/Answer`). A fake in tests records what it was called with.
public protocol RequestResponder: Sendable {
    func respond(to request: HuddleRequest, with answer: RequestAnswer) async throws
}

/// Where PKCE tokens live (`App/Auth`'s Keychain-backed store on the Mac; an in-memory fake in
/// tests). Plain tuple, not a named struct, so this file (Contract) never depends on a type the
/// auth lane owns.
public protocol TokenStore: Sendable {
    func load() -> (accessToken: String, refreshToken: String, expiresAt: Double)?
    func save(accessToken: String, refreshToken: String, expiresAt: Double)
    func clear()
}
