import Foundation

/// What the app sends back for one `HuddleRequest` (`Core/Answer` turns this into the gateway's
/// `approval.respond` / `clarify.respond` wire frame).
public enum RequestAnswer: Codable, Equatable, Sendable {
    /// Allow a `.permission` request.
    case allow
    /// Deny a `.permission` request, with an optional note explaining why (shown to the agent).
    case deny(note: String?)
    /// Answer a `.question` request: question id -> the picked option label(s), or free text
    /// typed into "Other answer…".
    case answers(picks: [String: [String]])
}
