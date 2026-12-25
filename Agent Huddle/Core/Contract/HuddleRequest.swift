import Foundation

/// Which wire a `HuddleRequest` needs answered on (`docs/design/link-probe.md`): the gateway's
/// `approval.respond` RPC for `.permission`, `clarify.respond` for `.question`.
public enum RequestKind: String, Codable, Equatable, Sendable {
    case permission
    case question

    /// An unrecognised kind decodes as `.question`: it is the side that only needs an answer
    /// (never runs a command), the safer of the two to guess wrong.
    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = RequestKind(rawValue: raw) ?? .question
    }
}

/// A permission or question prompt waiting on Johnny, surfaced on its agent's row/card.
public struct HuddleRequest: Codable, Equatable, Sendable {
    /// Equal to the gateway's own `prompt_id` (`session_pending_controls.py`), so an answer can
    /// be sent back with the exact id the gateway is waiting on.
    public let id: String
    public let agentId: String
    public let kind: RequestKind
    /// One-line summary: the command for `.permission` (`Bash: npx hyperframes render …`), or
    /// the first question's text for `.question`.
    public let summary: String
    /// Extra detail beyond `summary` (e.g. a tool description). Nil when there is none.
    public let detail: String?
    /// Populated for `.question` requests; empty for `.permission`.
    public let questions: [HuddleQuestion]
    /// The gateway session this prompt belongs to, when the feed knows it (needed to answer
    /// over `/api/ws`). Nil for a request whose session id the feed didn't resolve yet.
    public let sessionId: String?
    /// The gateway's `execution_generation` counter, carried back on the answer so a stale
    /// answer (session restarted meanwhile) is rejected rather than silently misapplied.
    public let executionGeneration: Int?
    public let createdAt: Double

    private enum CodingKeys: String, CodingKey {
        case id
        case agentId = "agent_id"
        case kind, summary, detail, questions
        case sessionId = "session_id"
        case executionGeneration = "execution_generation"
        case createdAt = "created_at"
    }

    public init(
        id: String, agentId: String, kind: RequestKind, summary: String, detail: String?,
        questions: [HuddleQuestion], sessionId: String?, executionGeneration: Int?, createdAt: Double
    ) {
        self.id = id
        self.agentId = agentId
        self.kind = kind
        self.summary = summary
        self.detail = detail
        self.questions = questions
        self.sessionId = sessionId
        self.executionGeneration = executionGeneration
        self.createdAt = createdAt
    }
}
