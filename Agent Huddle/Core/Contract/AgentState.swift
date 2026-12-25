import Foundation

/// The one state a `HuddleAgent` row is in right now. Set by the feed from the same files the
/// team already writes (delegation manifests, harness runs, progress logs) — never by a model call.
public enum AgentState: String, Codable, Equatable, Sendable {
    /// Actively running a step; the row shows its progress bar.
    case working
    /// A permission prompt is open for this agent (`HuddleRequest.kind == .permission`).
    case needsPermission = "needs_permission"
    /// A question prompt is open for this agent (`HuddleRequest.kind == .question`).
    case asksQuestion = "asks_question"
    /// Finished successfully; no open request. Rows older than an hour collapse into
    /// "done earlier" (`GroupingRules`, feed lane).
    case done
    /// Finished with an error; shown distinctly from `.done` so Johnny knows to look.
    case failed
    /// No active work and nothing pending — the quiet state, shown dimmed.
    case idle

    /// Unknown state strings decode to `.idle`: the safest fallback is "nothing to see here"
    /// rather than falsely claiming attention (`.needsPermission`/`.asksQuestion`) or falsely
    /// claiming success (`.done`).
    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = AgentState(rawValue: raw) ?? .idle
    }
}
