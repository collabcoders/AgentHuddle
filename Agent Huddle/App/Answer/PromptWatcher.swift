import Foundation

/// Watches the gateway for open prompts on the feed's Slack sessions over one `/api/ws` socket.
/// Lane `prompts` owns this file; lane `wire` calls it. Stub: never connects.
@MainActor
final class PromptWatcher {
    /// Every open prompt, by session id. Called on each change, with the complete picture.
    var onChange: ([String: [HuddleRequest]]) -> Void = { _ in }
    /// One plain sentence when prompts cannot be read right now; nil once they can again (D12).
    var onProblem: (String?) -> Void = { _ in }

    private let baseURL: URL
    private let tokenProvider: @Sendable () async throws -> String

    init(baseURL: URL, tokenProvider: @escaping @Sendable () async throws -> String) {
        self.baseURL = baseURL
        self.tokenProvider = tokenProvider
    }

    /// The complete set of sessions to watch; called after every feed, usually unchanged.
    func watch(sessionIds: Set<String>) {}

    func stop() {}
}
