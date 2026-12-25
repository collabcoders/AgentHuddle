import Foundation

/// Pure ordering/grouping decisions over a feed (feed lane owns this file): attention first,
/// done-earlier collapsing, and dismissals that return once an agent works again (D7, round-2
/// item B.4). One dictionary, id -> epoch-seconds crossed off, covers both group ids and agent
/// ids (an id is unambiguous: groups and agents never share an id space).
public enum GroupingRules {
    /// True when `agent` should stay hidden having been crossed off at `dismissedAt[agent.id]`:
    /// false (never hidden) once it has an open request, or once it has been `.working` again
    /// SINCE being crossed off. An agent crossed off while already `.working` disappears at once
    /// (its `updatedAt` predates the crossing-off, so the "since" check fails).
    public static func isDismissed(_ agent: HuddleAgent, dismissedAt: [String: Double]) -> Bool {
        guard let crossedOffAt = dismissedAt[agent.id] else { return false }
        if !agent.requests.isEmpty { return false }
        if agent.state == .working && agent.updatedAt > crossedOffAt { return false }
        return true
    }

    /// `group`'s agents still visible (the team screen must hide crossed-off members too).
    public static func visibleAgents(_ group: HuddleGroup, dismissedAt: [String: Double]) -> [HuddleAgent] {
        group.agents.filter { !isDismissed($0, dismissedAt: dismissedAt) }
    }

    /// Visible groups: a group with nothing left to show (every agent individually dismissed)
    /// is hidden; a group itself crossed off (`dismissedAt[group.id]`) stays hidden unless some
    /// agent has an open request or went `.working` again since.
    public static func visibleGroups(_ feed: HuddleFeed, dismissedAt: [String: Double]) -> [HuddleGroup] {
        feed.groups.filter { group in
            let agentsLeft = visibleAgents(group, dismissedAt: dismissedAt)
            guard !agentsLeft.isEmpty else { return false }
            if let groupCrossedOffAt = dismissedAt[group.id] {
                return agentsLeft.contains { agent in
                    !agent.requests.isEmpty || (agent.state == .working && agent.updatedAt > groupCrossedOffAt)
                }
            }
            return true
        }
    }

    /// `visibleGroups` ordered with "needs Johnny" first, feed order otherwise.
    public static func orderedGroups(_ feed: HuddleFeed, dismissedAt: [String: Double]) -> [HuddleGroup] {
        let visible = visibleGroups(feed, dismissedAt: dismissedAt)
        let withAttention = visible.filter { group in group.agents.contains { !$0.requests.isEmpty } }
        let withoutAttention = visible.filter { group in !group.agents.contains { !$0.requests.isEmpty } }
        return withAttention + withoutAttention
    }

    /// Groups whose every agent finished more than `thresholdSeconds` ago (default 1h, D5):
    /// these collapse into the single "done earlier" row.
    public static func doneEarlierGroups(_ groups: [HuddleGroup], now: Double, thresholdSeconds: Double = 3600) -> [HuddleGroup] {
        groups.filter { group in
            group.agents.allSatisfy { $0.state == .done && (now - $0.updatedAt) > thresholdSeconds }
        }
    }

    /// The groups the main list shows directly (everything not collapsed into "done earlier").
    public static func recentGroups(_ groups: [HuddleGroup], now: Double, thresholdSeconds: Double = 3600) -> [HuddleGroup] {
        let collapsedIds = Set(doneEarlierGroups(groups, now: now, thresholdSeconds: thresholdSeconds).map(\.id))
        return groups.filter { !collapsedIds.contains($0.id) }
    }
}
