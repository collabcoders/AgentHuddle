import Foundation

/// What the minimized icon shows (W6). Pure: takes the same `visibleGroups`/`visibleAgents`
/// (`GroupingRules`) the list itself uses, so a crossed-off agent is skipped the same way
/// everywhere, and an agent with a fresh request un-crosses-off exactly as the list does.
public enum MascotMood: Equatable, Sendable {
    /// An open request is waiting (badge shown); the robot stands still.
    case asking
    /// The `.working` agent whose stretch of work started most recently; bounces.
    case jumping
    /// The last completed agent, or nothing is happening at all; stands still.
    case still
}

public struct Mascot: Equatable, Sendable {
    /// Nil only when there are no visible agents at all (the neutral dim robot).
    public let agentId: String?
    public let title: String?
    public let mood: MascotMood

    public init(agentId: String?, title: String?, mood: MascotMood) {
        self.agentId = agentId
        self.title = title
        self.mood = mood
    }
}

public enum MascotRules {
    /// W6's four-step order, over every agent not crossed off (`GroupingRules.visibleGroups`/
    /// `visibleAgents` — the same functions the list uses, so an agent with a fresh request
    /// shows here exactly when it un-crosses-off there). Not limited to `recentGroups`: a
    /// `doneEarlier`-collapsed group's agent can still be the last completed one.
    public static func mascot(for feed: HuddleFeed, dismissedAt: [String: Double]) -> Mascot {
        let agents = GroupingRules.visibleGroups(feed, dismissedAt: dismissedAt)
            .flatMap { GroupingRules.visibleAgents($0, dismissedAt: dismissedAt) }

        // 1. An open request, oldest first.
        let asking = agents.filter { !$0.requests.isEmpty }
        if let agent = earliest(asking, by: { oldestRequestCreatedAt($0) }) {
            return Mascot(agentId: agent.id, title: agent.title, mood: .asking)
        }

        // 2. The `.working` agent whose stretch started latest; nil counts as oldest; ties
        // keep feed order (the first one found wins — a later equal value never replaces it).
        let working = agents.filter { $0.state == .working }
        if let agent = latest(working, by: { $0.workingSince ?? -Double.infinity }) {
            return Mascot(agentId: agent.id, title: agent.title, mood: .jumping)
        }

        // 3. The last completed agent (`.done` or `.failed`), latest `updatedAt` first.
        let completed = agents.filter { $0.state == .done || $0.state == .failed }
        if let agent = latest(completed, by: \.updatedAt) {
            return Mascot(agentId: agent.id, title: agent.title, mood: .still)
        }

        // 4. Otherwise the most recently updated agent of any other state (e.g. `.idle`).
        if let agent = latest(agents, by: \.updatedAt) {
            return Mascot(agentId: agent.id, title: agent.title, mood: .still)
        }

        // No agents at all: the neutral dim robot the empty list uses.
        return Mascot(agentId: nil, title: nil, mood: .still)
    }

    private static func oldestRequestCreatedAt(_ agent: HuddleAgent) -> Double {
        agent.requests.map(\.createdAt).min() ?? .greatestFiniteMagnitude
    }

    /// The element with the smallest key; on a tie, the first one in `items` (feed order) wins.
    private static func earliest<T>(_ items: [T], by key: (T) -> Double) -> T? {
        guard var best = items.first else { return nil }
        var bestKey = key(best)
        for item in items.dropFirst() {
            let itemKey = key(item)
            if itemKey < bestKey {
                best = item
                bestKey = itemKey
            }
        }
        return best
    }

    /// The element with the largest key; on a tie, the first one in `items` (feed order) wins —
    /// a STRICT `>` comparison, so an equal later value never displaces the earlier winner.
    private static func latest<T>(_ items: [T], by key: (T) -> Double) -> T? {
        guard var best = items.first else { return nil }
        var bestKey = key(best)
        for item in items.dropFirst() {
            let itemKey = key(item)
            if itemKey > bestKey {
                best = item
                bestKey = itemKey
            }
        }
        return best
    }
}
