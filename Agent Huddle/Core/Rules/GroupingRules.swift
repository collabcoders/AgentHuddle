import Foundation

/// Pure ordering/grouping decisions over a feed (feed lane owns this file): attention first,
/// done-earlier collapsing, and dismissals that return once an agent works again (D7). One
/// dictionary, id -> epoch-seconds crossed off, covers both group ids and agent ids (an id is
/// unambiguous: groups and agents never share an id space).
///
/// `workingSince` (not `updatedAt`) decides whether a crossed-off row returns: `updatedAt` moves
/// on every step a working agent takes, so using it meant a working agent Johnny crossed off
/// came straight back on literally the next poll. `workingSince` only moves when a NEW stretch of
/// work starts, so a crossed-off row stays hidden through the rest of the stretch he dismissed it
/// during, and only returns once a genuinely new one begins (or it gets a fresh open request).
public enum GroupingRules {
    /// True when `agent` should stay hidden having been crossed off at `dismissedAt[agent.id]`:
    /// false (never hidden) once it has an open request, or once `workingSince` is later than the
    /// time it was crossed off (a new stretch of work started since). `workingSince == nil`
    /// (not currently working, or the feed couldn't tell) means it stays hidden.
    public static func isDismissed(_ agent: HuddleAgent, dismissedAt: [String: Double]) -> Bool {
        guard let crossedOffAt = dismissedAt[agent.id] else { return false }
        if !agent.requests.isEmpty { return false }
        if let workingSince = agent.workingSince, workingSince > crossedOffAt { return false }
        return true
    }

    /// `group`'s agents still visible (the team screen must hide crossed-off members too).
    public static func visibleAgents(_ group: HuddleGroup, dismissedAt: [String: Double]) -> [HuddleAgent] {
        group.agents.filter { !isDismissed($0, dismissedAt: dismissedAt) }
    }

    /// Visible groups: a group with nothing left to show (every agent individually dismissed)
    /// is hidden; a group itself crossed off (`dismissedAt[group.id]`) stays hidden unless some
    /// member has an open request, or some member's `workingSince` is later than the time the
    /// GROUP was crossed off (same rule as a single agent, applied to "any member").
    public static func visibleGroups(_ feed: HuddleFeed, dismissedAt: [String: Double]) -> [HuddleGroup] {
        feed.groups.filter { group in
            let agentsLeft = visibleAgents(group, dismissedAt: dismissedAt)
            guard !agentsLeft.isEmpty else { return false }
            if let groupCrossedOffAt = dismissedAt[group.id] {
                return agentsLeft.contains { agent in
                    !agent.requests.isEmpty
                        || (agent.workingSince.map { $0 > groupCrossedOffAt } ?? false)
                }
            }
            return true
        }
    }

    /// `visibleGroups` ordered: groups with an open request first (oldest request's
    /// `createdAt` first among those), then groups with a `.working` member, then `.failed`,
    /// then `.idle`, then everything else (`.done`); feed order inside each bucket, which also
    /// keeps the order from jumping around on every poll when nothing that matters changed.
    public static func orderedGroups(_ feed: HuddleFeed, dismissedAt: [String: Double]) -> [HuddleGroup] {
        let visible = visibleGroups(feed, dismissedAt: dismissedAt)
        return visible.enumerated()
            .sorted { lhs, rhs in
                let leftBucket = bucket(lhs.element)
                let rightBucket = bucket(rhs.element)
                if leftBucket != rightBucket { return leftBucket < rightBucket }
                if leftBucket == 0 {
                    let leftOldest = oldestRequestCreatedAt(lhs.element)
                    let rightOldest = oldestRequestCreatedAt(rhs.element)
                    if leftOldest != rightOldest { return leftOldest < rightOldest }
                }
                // Same bucket (and, for bucket 0, the same oldest-request time): keep the feed's
                // own order so nothing reshuffles between polls with no real change.
                return lhs.offset < rhs.offset
            }
            .map(\.element)
    }

    /// Groups whose every agent is `.done` or `.idle`, with no activity in the last
    /// `thresholdSeconds` (default 1h, D5): these collapse into the single "done earlier" row.
    /// A group with any `.failed` member (or any open request/working member) never qualifies,
    /// no matter how old.
    public static func doneEarlierGroups(_ groups: [HuddleGroup], now: Double, thresholdSeconds: Double = 3600) -> [HuddleGroup] {
        groups.filter { group in
            guard !group.agents.isEmpty else { return false }
            guard group.agents.allSatisfy({ $0.state == .done || $0.state == .idle }) else { return false }
            let lastChangeAt = group.agents.map(\.updatedAt).max() ?? 0
            return (now - lastChangeAt) > thresholdSeconds
        }
    }

    /// The groups the main list shows directly (everything not collapsed into "done earlier"),
    /// and never a group with an empty `agents` array (that can only ever render a blank row).
    public static func recentGroups(_ groups: [HuddleGroup], now: Double, thresholdSeconds: Double = 3600) -> [HuddleGroup] {
        let collapsedIds = Set(doneEarlierGroups(groups, now: now, thresholdSeconds: thresholdSeconds).map(\.id))
        return groups.filter { !$0.agents.isEmpty && !collapsedIds.contains($0.id) }
    }

    /// Bucket 0 = asking, 1 = working, 2 = failed, 3 = idle, 4 = everything else (done and any
    /// state this app doesn't otherwise prioritise). `.contains` never indexes into `agents`, so
    /// an empty array (defensively — callers already filter those out upstream) just falls
    /// through to the lowest-priority bucket rather than crashing.
    private static func bucket(_ group: HuddleGroup) -> Int {
        if group.agents.contains(where: { !$0.requests.isEmpty }) { return 0 }
        if group.agents.contains(where: { $0.state == .working }) { return 1 }
        if group.agents.contains(where: { $0.state == .failed }) { return 2 }
        if group.agents.contains(where: { $0.state == .idle }) { return 3 }
        return 4
    }

    /// The earliest `createdAt` among every open request in `group`; `.greatestFiniteMagnitude`
    /// (sorts last within the bucket) when `group` somehow has none — never forces an unwrap or
    /// indexes an empty collection.
    private static func oldestRequestCreatedAt(_ group: HuddleGroup) -> Double {
        group.agents.flatMap(\.requests).map(\.createdAt).min() ?? .greatestFiniteMagnitude
    }
}
