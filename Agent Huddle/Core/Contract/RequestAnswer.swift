import Foundation

/// What the app sends back for one `HuddleRequest`. Both `approval.respond` and `clarify.respond`
/// take a single string value (`choice` / `answer` —
/// `/opt/hermes/tui_gateway/contracts/canonical_sessions.py:397-402`,
/// `/opt/hermes/tui_gateway/contracts/canonical.py:491-495`); multi-select is the gateway's own
/// JSON-array-string encoding of several picks
/// (`/opt/hermes/approval/clarify_gateway.py:217-234`, built by `Core/Answer/AnswerFrames`, not
/// stored here). There is no separate "deny with a note": Deny is just picking the `"deny"`
/// token, always present in a permission prompt's own `choices`
/// (`/opt/hermes/gateway/session_pending_controls.py:54`).
public enum RequestAnswer: Codable, Equatable, Sendable {
    /// Picks one of the prompt's own `HuddleRequest.choices` — Allow/Deny/session/always for a
    /// `.permission` request, or (non-multi-select) a single answer for a `.question` request,
    /// including free text typed into "Other answer…" when it isn't one of the listed choices.
    case choice(String)
    /// A multi-select `.question`'s picked labels, in pick order.
    case multiChoice([String])
}
