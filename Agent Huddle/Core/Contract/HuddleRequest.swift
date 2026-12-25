import Foundation

/// Which wire a `HuddleRequest` needs answered on: the gateway's `approval.respond` for
/// `.permission`, `clarify.respond` for `.question`. `.unknown` is a kind string this app
/// doesn't recognise — never answerable, shown with only "In Slack"
/// (`/opt/hermes/gateway/session_pending_controls.py:59,91` sends `kind` as a plain string,
/// always `"approval"` or `"clarify"` today, but nothing stops a future value; this app must
/// never let the user "answer" something it doesn't understand).
public enum RequestKind: String, Codable, Equatable, Sendable {
    case permission
    case question
    case unknown

    /// An unrecognised kind decodes as `.unknown`, never `.question` (round-2 fix): `.question`
    /// would let the user send an answer the gateway never asked for and that is refused or
    /// silently dropped.
    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = RequestKind(rawValue: raw) ?? .unknown
    }
}

/// A permission or question prompt waiting on Johnny, surfaced on its agent's row/card. Shape
/// matches `CanonicalPendingPrompt`
/// (`/opt/hermes/tui_gateway/contracts/canonical_sessions.py:127-156`) and what
/// `gateway/session_pending_controls.py::register`/`register_clarify` (lines 47-101) actually
/// publish — not invented.
public struct HuddleRequest: Codable, Equatable, Sendable {
    /// Equal to the gateway's own `prompt_id` (`session_pending_controls.py:53,91`), so an
    /// answer can be sent back with the exact id the gateway is waiting on.
    public let id: String
    public let agentId: String
    public let kind: RequestKind
    /// One-line summary: the redacted command for `.permission`
    /// (`session_pending_controls.py:61`, `_redact_approval_command`), or the question text for
    /// `.question` (`session_pending_controls.py:93`).
    public let summary: String
    /// Extra detail beyond `summary` (e.g. a tool description). Nil when there is none.
    public let detail: String?
    /// The prompt's own offered choices, verbatim
    /// (`CanonicalPendingPrompt.choices`, canonical_sessions.py:131): for `.permission`,
    /// action tokens like `["once", "deny", "session", "always"]`
    /// (`session_pending_controls.py:54-58` — always includes `"once"` and `"deny"`; `"session"`
    /// and `"always"` are each conditional); for `.question`, the actual answer option strings
    /// (`register_clarify`, line 94). Empty for an open-ended question (free text only).
    public let choices: [String]
    /// The clarify prompt's own `question` text (canonical_sessions.py:139); nil for
    /// `.permission` (which has none — the command IS the thing to approve).
    public let question: String?
    /// The clarify prompt's own `multi_select` (canonical_sessions.py:140); always false for
    /// `.permission`.
    public let multiSelect: Bool
    /// True when the prompt carries `jobs` (canonical_sessions.py:138, a batched schedule card).
    /// Answering one needs `include` (`approval/clarify_gateway.py` — wait: `gateway/session_pending_controls.py:166-181`'s `_include`), which this app does not build; such a
    /// card offers only Deny and "In Slack" (never Allow).
    public let hasJobs: Bool
    /// The gateway session this prompt belongs to, when the feed knows it (needed to answer
    /// over `/api/ws`). Nil for a request whose session id the feed didn't resolve yet.
    public let sessionId: String?
    /// The gateway's `execution_generation` counter, carried back on the answer so a stale
    /// answer (session restarted meanwhile) is rejected rather than silently misapplied
    /// (`CanonicalControlParams`, canonical_sessions.py:362-363).
    public let executionGeneration: Int?
    public let createdAt: Double

    private enum CodingKeys: String, CodingKey {
        case id
        case agentId = "agent_id"
        case kind, summary, detail, choices, question
        case multiSelect = "multi_select"
        case hasJobs = "has_jobs"
        case sessionId = "session_id"
        case executionGeneration = "execution_generation"
        case createdAt = "created_at"
    }

    public init(
        id: String, agentId: String, kind: RequestKind, summary: String, detail: String?,
        choices: [String], question: String?, multiSelect: Bool, hasJobs: Bool,
        sessionId: String?, executionGeneration: Int?, createdAt: Double
    ) {
        self.id = id
        self.agentId = agentId
        self.kind = kind
        self.summary = summary
        self.detail = detail
        self.choices = choices
        self.question = question
        self.multiSelect = multiSelect
        self.hasJobs = hasJobs
        self.sessionId = sessionId
        self.executionGeneration = executionGeneration
        self.createdAt = createdAt
    }
}
