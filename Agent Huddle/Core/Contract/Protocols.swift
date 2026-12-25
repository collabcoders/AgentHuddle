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

/// Where the native sign-in session lives (`App/Auth`'s Keychain-backed store on the Mac; an
/// in-memory fake in tests). One Codable `StoredSession` (Contract, not a lane-owned type), per
/// PM review item D: a bare tuple lost `provider`/`user_id`/`login_id`, which refresh/logout need.
public protocol TokenStore: Sendable {
    func load() -> StoredSession?
    func save(_ session: StoredSession)
    func clear()
}
