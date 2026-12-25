import Foundation

/// Diffs two feeds by request/agent id (round-2 item B.2), pure so `HuddleStore` can be tested
/// without a real feed loop.
public enum FeedDiff {
    public struct Result: Equatable {
        public let newRequests: [HuddleRequest]
        public let finishedAgentIds: [String]

        public init(newRequests: [HuddleRequest], finishedAgentIds: [String]) {
            self.newRequests = newRequests
            self.finishedAgentIds = finishedAgentIds
        }
    }

    /// `old` nil = the very first feed after launch: every request already open is reported in
    /// `newRequests` (an agent that already needs Johnny when the app opens must still surface
    /// it), but `finishedAgentIds` is always empty — there is no prior state an agent could have
    /// transitioned FROM `.working`, so nothing is reported as "just finished" on launch.
    public static func diff(old: HuddleFeed?, new: HuddleFeed) -> Result {
        let oldRequestIds: Set<String> = Set((old?.groups ?? []).flatMap(\.agents).flatMap(\.requests).map(\.id))
        let newAgents = new.groups.flatMap(\.agents)
        let newRequests = newAgents.flatMap(\.requests).filter { !oldRequestIds.contains($0.id) }

        var finished: [String] = []
        if let old {
            // Round-2 defect 12: a repeated agent id in feed data must never crash the app —
            // `uniqueKeysWithValues:` traps on a duplicate key. Keep the first occurrence instead.
            let oldStates = Dictionary(old.groups.flatMap(\.agents).map { ($0.id, $0.state) }, uniquingKeysWith: { first, _ in first })
            for agent in newAgents where oldStates[agent.id] == .working && (agent.state == .done || agent.state == .failed) {
                finished.append(agent.id)
            }
        }
        return Result(newRequests: newRequests, finishedAgentIds: finished)
    }
}
