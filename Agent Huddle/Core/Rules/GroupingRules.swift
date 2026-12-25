import Foundation

/// Pure ordering/grouping decisions over a feed (feed lane owns this file): attention first,
/// done-earlier collapsing, and dismissals that return once an agent works again (D7).
public enum GroupingRules {
    /// Visible groups: dismissed ids are hidden unless that agent is `.working` again (crossing
    /// a row off is "for now", never permanent and never stops the agent).
    public static func visibleGroups(_ feed: HuddleFeed, dismissedIds: Set<String>) -> [HuddleGroup] {
        feed.groups.filter { group in
            !group.agents.allSatisfy { dismissedIds.contains($0.id) && $0.state != .working }
        }
    }

    /// `visibleGroups` ordered with "needs Johnny" first, feed order otherwise.
    public static func orderedGroups(_ feed: HuddleFeed, dismissedIds: Set<String>) -> [HuddleGroup] {
        let visible = visibleGroups(feed, dismissedIds: dismissedIds)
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
