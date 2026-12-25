import Foundation

/// Errors building a wire frame — the frame is never sent with an empty/zero stand-in id (PM
/// review item D: "an answer with a missing session_id or execution_generation is a visible
/// failure, never sent as \"\" or 0").
public enum AnswerFrameError: Error, Equatable, Sendable {
    case missingSessionId
    case missingExecutionGeneration
    /// `request.kind` and `answer`'s case don't make sense together (e.g. `.multiChoice` for a
    /// `.permission` request, or any answer at all for `.unknown`).
    case unsupportedCombination
}

/// Builds the gateway's `/api/ws` JSON-RPC frames for answering a request
/// (`docs/design/answer-path.md`). Frames are plain JSON values (`[String: Any]`) so this file
/// has no dependency on whichever socket/encoding library `App/Answer` ends up using. Every
/// JSON-RPC request needs its own `id` (the reply echoes it back along with
/// `{status: resolved | already_resolved, prompt_id}` — `PromptResponseResult`,
/// `/opt/hermes/tui_gateway/contracts/canonical.py:498-500`); callers (the answer lane's
/// `AnswerSocket`) own the id counter and pass it in, so this file stays a pure function.
public enum AnswerFrames {
    /// `approval.respond` — `CanonicalApprovalParams`
    /// (`/opt/hermes/tui_gateway/contracts/canonical_sessions.py:397-402`): `session_id`,
    /// `execution_generation`, `prompt_id`, `choice` (must be one of the prompt's own `choices`;
    /// this app never builds `include`, so it never sends a `jobs` prompt's allow — those are
    /// Deny-or-"In Slack"-only, `HuddleRequest.hasJobs`).
    public static func approvalRespond(request: HuddleRequest, choice: String, rpcId: Int) throws -> [String: Any] {
        let (sessionId, generation) = try requireIds(request)
        return [
            "jsonrpc": "2.0",
            "id": rpcId,
            "method": "approval.respond",
            "params": [
                "session_id": sessionId,
                "execution_generation": generation,
                "prompt_id": request.id,
                "choice": choice,
            ],
        ]
    }

    /// `clarify.respond` — `ClarifyRespondParams`
    /// (`/opt/hermes/tui_gateway/contracts/canonical.py:491-495`): `session_id`,
    /// `execution_generation`, `prompt_id`, `answer` (one string; an empty string is the
    /// gateway's own documented skip, `gateway/session_pending_controls.py:155-156` — this app
    /// never sends that automatically).
    public static func clarifyRespond(request: HuddleRequest, answer: String, rpcId: Int) throws -> [String: Any] {
        let (sessionId, generation) = try requireIds(request)
        return [
            "jsonrpc": "2.0",
            "id": rpcId,
            "method": "clarify.respond",
            "params": [
                "session_id": sessionId,
                "execution_generation": generation,
                "prompt_id": request.id,
                "answer": answer,
            ],
        ]
    }

    /// Picks the right frame shape for any `RequestAnswer`, validating ids first.
    public static func frame(for request: HuddleRequest, answer: RequestAnswer, rpcId: Int) throws -> [String: Any] {
        switch (request.kind, answer) {
        case (.permission, .choice(let token)):
            return try approvalRespond(request: request, choice: token, rpcId: rpcId)
        case (.question, .choice(let text)):
            return try clarifyRespond(request: request, answer: text, rpcId: rpcId)
        case (.question, .multiChoice(let labels)):
            return try clarifyRespond(request: request, answer: encodeMultiSelect(labels), rpcId: rpcId)
        default:
            throw AnswerFrameError.unsupportedCombination
        }
    }

    private static func requireIds(_ request: HuddleRequest) throws -> (sessionId: String, generation: Int) {
        guard let sessionId = request.sessionId, !sessionId.isEmpty else { throw AnswerFrameError.missingSessionId }
        guard let generation = request.executionGeneration else { throw AnswerFrameError.missingExecutionGeneration }
        return (sessionId, generation)
    }

    /// Exactly `approval/clarify_gateway.py::_coerce_multi_select_text`'s encoding (lines
    /// 217-234): a JSON array of the picked labels, in pick order, de-duplicated.
    public static func encodeMultiSelect(_ labels: [String]) -> String {
        var seen = Set<String>()
        let ordered = labels.filter { seen.insert($0).inserted }
        let data = (try? JSONSerialization.data(withJSONObject: ordered)) ?? Data("[]".utf8)
        return String(data: data, encoding: .utf8) ?? "[]"
    }
}
