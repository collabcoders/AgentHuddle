import Foundation

/// Pure rules for prompts read straight from the gateway (`App/Answer/PromptWatcher.swift`). The
/// feed plugin cannot see open prompts (`Server/huddle/README.md`), so the app attaches to the
/// feed's Slack sessions over `/api/ws` and lays what it finds over the feed here.
/// Lane `prompts` owns this file.
public enum PromptRules {
    /// The gateway sessions worth watching: every agent's `sessionId`, without duplicates.
    public static func sessionIds(in feed: HuddleFeed) -> Set<String> {
        Set(feed.groups.flatMap(\.agents).compactMap(\.sessionId))
    }

    /// `feed` with `prompts` (session id -> its open requests, oldest first) placed on the agent
    /// that carries that `sessionId`. Stub: returns the feed unchanged.
    public static func merging(_ feed: HuddleFeed, prompts: [String: [HuddleRequest]]) -> HuddleFeed {
        feed
    }
}
