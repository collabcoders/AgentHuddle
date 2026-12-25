import Foundation

/// One row at the team/detail level: a single PM, developer or reviewer.
public struct HuddleAgent: Codable, Equatable, Sendable {
    public let id: String
    /// The `HuddleGroup` this agent belongs to.
    public let groupId: String
    public let role: AgentRole
    public let title: String
    /// The short line under the title (the video's "Rendering animations").
    public let statusLine: String
    public let state: AgentState
    /// Nil when the agent has no bar to show yet (e.g. just started, or `.idle`).
    public let progress: HuddleProgress?
    public let steps: [HuddleStep]
    /// Nil until the agent has run at least one command.
    public let terminal: TerminalSnapshot?
    /// Deep link to this agent's Slack thread (the arrow / "In Slack" button). Nil when the
    /// session didn't start from Slack (no thread to jump to).
    public let slackUrl: String?
    /// Open permission/question prompts for this agent, oldest first. Usually 0 or 1; `queue`
    /// demo variant shows more than one.
    public let requests: [HuddleRequest]
    /// When this row last changed, epoch seconds — used for "done earlier" collapsing and the
    /// stale-feed age label (D12).
    public let updatedAt: Double
    /// When the CURRENT stretch of work began, epoch seconds; it does not move while the agent
    /// keeps working. Nil whenever `state` is not `.working`, or the feed cannot tell. A crossed-off
    /// row returns only when this is later than the time it was crossed off (`updatedAt` moves on
    /// every step, so it cannot answer that).
    public let workingSince: Double?
    /// The gateway session behind this row, only for a PM whose session started in Slack; nil for
    /// everyone else. The app attaches to it to read open prompts. Never set for a local session:
    /// an attached client changes how the gateway treats those.
    public let sessionId: String?

    private enum CodingKeys: String, CodingKey {
        case id
        case groupId = "group_id"
        case role, title
        case statusLine = "status_line"
        case state, progress, steps, terminal
        case slackUrl = "slack_url"
        case requests
        case updatedAt = "updated_at"
        case workingSince = "working_since"
        case sessionId = "session_id"
    }

    public init(
        id: String, groupId: String, role: AgentRole, title: String, statusLine: String,
        state: AgentState, progress: HuddleProgress?, steps: [HuddleStep], terminal: TerminalSnapshot?,
        slackUrl: String?, requests: [HuddleRequest], updatedAt: Double,
        workingSince: Double? = nil, sessionId: String? = nil
    ) {
        self.id = id
        self.groupId = groupId
        self.role = role
        self.title = title
        self.statusLine = statusLine
        self.state = state
        self.progress = progress
        self.steps = steps
        self.terminal = terminal
        self.slackUrl = slackUrl
        self.requests = requests
        self.updatedAt = updatedAt
        self.workingSince = workingSince
        self.sessionId = sessionId
    }
}
