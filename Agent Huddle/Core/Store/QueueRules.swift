import Foundation

/// Pure queue navigation for an agent's requests (round-2 item B.6): which one is focused, its
/// "i of n" position, and moving left/right.
public enum QueueRules {
    /// The request an agent's card currently shows: the one the store focused via
    /// `moveInQueue`, else the oldest (`HuddleAgent.requests` is already oldest-first).
    public static func focusedRequest(for agent: HuddleAgent, focusedId: String?) -> HuddleRequest? {
        if let focusedId, let match = agent.requests.first(where: { $0.id == focusedId }) { return match }
        return agent.requests.first
    }

    /// 1-based `(index, count)` of `request` within its agent's queue.
    public static func position(of request: HuddleRequest, in agent: HuddleAgent) -> (index: Int, count: Int) {
        let index = (agent.requests.firstIndex { $0.id == request.id } ?? 0) + 1
        return (index, agent.requests.count)
    }

    /// The request id `delta` away from `current` in `agent`'s queue, wrapping around; `current`
    /// itself when the queue has 0-1 entries or `current` isn't in it.
    public static func moveInQueue(current: HuddleRequest, agent: HuddleAgent, by delta: Int) -> String {
        let queue = agent.requests
        guard queue.count > 1, let index = queue.firstIndex(where: { $0.id == current.id }) else { return current.id }
        let next = ((index + delta) % queue.count + queue.count) % queue.count
        return queue[next].id
    }
}
