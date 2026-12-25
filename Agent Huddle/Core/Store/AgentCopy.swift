import Foundation

/// One shared copy for "this agent's open requests changed" (round-3 items 3 and 4). Two call
/// sites (`AnsweredRequestFilter.removingAnswered` below and `HuddleStore.removeRequestFromFeed`)
/// used to each hand-rebuild a `HuddleAgent` with its own explicit field list, and both dropped
/// `sessionId` (item 3 — silently detaching the agent from the prompt watcher's attachment point,
/// since nothing else ever reads it back in) while one of them also stamped `updatedAt` with the
/// Mac's own clock instead of keeping the feed's (item 4 — dismissals compare against the feed's
/// clock, defect 13). A single helper makes "every field but `requests`/`state` survives
/// untouched" true by construction instead of by each call site remembering the whole list.
public enum AgentCopy {
    /// `agent` with every request whose id is in `ids` removed, `state` folded back to
    /// `.working` (or to its next remaining request's kind) when that changes anything; `agent`
    /// itself, unchanged, when `ids` removes nothing (same early-out both original call sites had).
    public static func withRemainingRequests(_ agent: HuddleAgent, removing ids: Set<String>) -> HuddleAgent {
        let remaining = agent.requests.filter { !ids.contains($0.id) }
        guard remaining.count != agent.requests.count else { return agent }
        let newState: AgentState = remaining.isEmpty ? .working
            : (remaining[0].kind == .question ? .asksQuestion : .needsPermission)
        return HuddleAgent(
            id: agent.id, groupId: agent.groupId, role: agent.role, title: agent.title,
            statusLine: agent.statusLine, state: newState, progress: agent.progress,
            steps: agent.steps, terminal: agent.terminal, slackUrl: agent.slackUrl,
            requests: remaining, updatedAt: agent.updatedAt, workingSince: agent.workingSince,
            sessionId: agent.sessionId
        )
    }
}
