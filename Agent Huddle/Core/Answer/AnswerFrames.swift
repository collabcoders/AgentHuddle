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
    /// Deny-or-"In Slack"-only, `HuddleRequest.hasJobs`). `sessionId` is an explicit parameter,
    /// never read off `request.sessionId` directly (round-3 item 11): `respond()`/`respond_clarify()`
    /// never resolve a compression continuation the way `session.resume` does — the generic
    /// dispatcher builds a FRESH `SessionRef` straight from THIS call's own `session_id` param
    /// every time (`/opt/hermes/gateway/session_controls.py:521`, shared by every session-scoped
    /// method including `resume`/`detach`/`respond`), and `SessionAuthority.respond`'s
    /// `live = self.sessions[ref.session_id]` (`session_authority.py:1549`) is a literal dict-key
    /// lookup — not resolved again. So the id that must ride here is whichever one THIS
    /// connection's own `session.resume` reply actually named (`AnswerSocket.handshake`'s return
    /// value), which can differ from the asked `request.sessionId` when the gateway resolved a
    /// compression continuation to its lineage root.
    public static func approvalRespond(request: HuddleRequest, choice: String, sessionId: String, rpcId: Int) throws -> [String: Any] {
        guard !sessionId.isEmpty else { throw AnswerFrameError.missingSessionId }
        guard let generation = request.executionGeneration else { throw AnswerFrameError.missingExecutionGeneration }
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
    /// never sends that automatically). `sessionId` — see `approvalRespond`'s doc (round-3 item
    /// 11): never `request.sessionId` directly, always the id the matching `session.resume` reply
    /// actually named.
    public static func clarifyRespond(request: HuddleRequest, answer: String, sessionId: String, rpcId: Int) throws -> [String: Any] {
        guard !sessionId.isEmpty else { throw AnswerFrameError.missingSessionId }
        guard let generation = request.executionGeneration else { throw AnswerFrameError.missingExecutionGeneration }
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

    /// Picks the right frame shape for any `RequestAnswer`, validating ids first. `sessionId` is
    /// the id to actually send (round-3 item 11 — see `approvalRespond`'s doc): callers validate
    /// early with `request.sessionId` (nothing else is known yet) and rebuild with the resolved
    /// id once a handshake names one.
    public static func frame(for request: HuddleRequest, answer: RequestAnswer, sessionId: String, rpcId: Int) throws -> [String: Any] {
        switch (request.kind, answer) {
        case (.permission, .choice(let token)):
            return try approvalRespond(request: request, choice: token, sessionId: sessionId, rpcId: rpcId)
        case (.question, .choice(let text)):
            return try clarifyRespond(request: request, answer: text, sessionId: sessionId, rpcId: rpcId)
        case (.question, .multiChoice(let labels)):
            return try clarifyRespond(request: request, answer: encodeMultiSelect(labels), sessionId: sessionId, rpcId: rpcId)
        default:
            throw AnswerFrameError.unsupportedCombination
        }
    }

    /// Exactly `approval/clarify_gateway.py::_coerce_multi_select_text`'s encoding (lines
    /// 217-234): a JSON array of the picked labels, in pick order, de-duplicated.
    public static func encodeMultiSelect(_ labels: [String]) -> String {
        var seen = Set<String>()
        let ordered = labels.filter { seen.insert($0).inserted }
        let data = (try? JSONSerialization.data(withJSONObject: ordered)) ?? Data("[]".utf8)
        return String(data: data, encoding: .utf8) ?? "[]"
    }

    // MARK: - Handshake (answer lane, round 3)

    /// `session.resume` — `CanonicalResumeParams` takes `session_id` bare
    /// (`/opt/hermes/tui_gateway/contracts/canonical_sessions.py:65-66`). This is the attach the
    /// gateway requires before it accepts an answer: `respond()` refuses `permission_denied` with
    /// `SUBSCRIPTION_REQUIRED` unless this connection's actor is already one of the session's live
    /// subscribers (`/opt/hermes/gateway/session_authority.py:1549-1557`,
    /// `/opt/hermes/gateway/session_contract.py:11`). `AnswerSocket` sends this once per connection,
    /// waits for its reply, then sends the real answer frame on the same socket; `PromptWatcher`
    /// sends it once per watched session on its own long-lived socket. `omit_messages: true`
    /// (`CanonicalResumeParams.omit_messages`, canonical_sessions.py:71) skips the full transcript
    /// read neither caller wants (`gateway/session_controls.py:977-978`: "the client pages the
    /// transcript itself ... a whole-lineage read here made every open of a long chat cost
    /// seconds") — without it, every attach downloaded the session's entire message history.
    public static func sessionResume(sessionId: String, rpcId: Int) -> [String: Any] {
        [
            "jsonrpc": "2.0",
            "id": rpcId,
            "method": "session.resume",
            "params": ["session_id": sessionId, "omit_messages": true],
        ]
    }

    /// `session.detach` — `PromptWatcher`'s only other outgoing method, sent when a session drops
    /// out of the watched set. Params are exactly `{session_id, subscription_id}`
    /// (`/opt/hermes/gateway/session_controls.py:1042`: anything else, including a free-floating
    /// `session_id` without its matching `subscription_id`, is `invalid_params`). NEVER takes an
    /// `end_reason` parameter — the gateway only treats a detach as this viewer CLOSING the
    /// conversation for everyone when one is present (`session_controls.py:1046-1049`,
    /// `session_authority.py:561-564`); omitting it (the only thing this app ever sends) is just
    /// "a viewer leaving" (`session_authority.py:1046` doc comment), which is all a watcher giving
    /// up a session it no longer needs to track should ever do.
    public static func sessionDetach(sessionId: String, subscriptionId: String, rpcId: Int) -> [String: Any] {
        [
            "jsonrpc": "2.0",
            "id": rpcId,
            "method": "session.detach",
            "params": ["session_id": sessionId, "subscription_id": subscriptionId],
        ]
    }

    /// The gateway's unsolicited post-accept frame
    /// (`/opt/hermes/tui_gateway/ws.py:1011-1014`: `method: "event"`, `params.type:
    /// "gateway.ready"`) — carries no `id`, so `matchedReply` already skips it; named separately
    /// so a caller/test can assert a connection's very first frame is this, not a reply.
    public static func isGatewayReady(_ frame: [String: Any]) -> Bool {
        guard frame["method"] as? String == "event",
              let params = frame["params"] as? [String: Any] else { return false }
        return params["type"] as? String == "gateway.ready"
    }

    /// One JSON-RPC reply, matched to a specific outstanding request's `id`.
    public enum RPCReply: Sendable {
        /// `frame["result"]`, still a raw dict — `receipt(from:)` interprets an answer's own
        /// shape (`PromptResponseResult`); `session.resume`'s result is never decoded further,
        /// its arrival alone is what unblocks the next frame.
        case result([String: Any])
        /// `frame["error"]["message"]` — the gateway's own reason token (`permission_denied`,
        /// `invalid_params`, `stale_generation`, `storage_unavailable`, …,
        /// `/opt/hermes/gateway/session_authority.py:581-586`): already the exact string a refusal
        /// was raised with (`exc.reason`), never invented here.
        case error(reason: String)
    }

    /// The reply `frame` carries for `rpcId`, or `nil` when `frame` is unrelated to it — a
    /// different request's reply, or an event (`clarify.request`, `gateway.ready`, another
    /// session's activity) with no `id` at all. `AnswerSocket` keeps reading frames until this
    /// returns non-nil or its own deadline passes, so an event arriving before the real reply is
    /// silently skipped, never mistaken for it.
    public static func matchedReply(rpcId: Int, in frame: [String: Any]) -> RPCReply? {
        guard let id = frame["id"] as? Int, id == rpcId else { return nil }
        if let error = frame["error"] as? [String: Any] {
            return .error(reason: (error["message"] as? String) ?? "unknown_error")
        }
        if let result = frame["result"] as? [String: Any] {
            return .result(result)
        }
        return nil
    }

    /// `PromptResponseResult` (`/opt/hermes/tui_gateway/contracts/canonical.py:498-500`) read out
    /// of an `approval.respond`/`clarify.respond` reply's `result` dict; `nil` for a shape this
    /// app does not recognise (treated as a malformed reply, never guessed at).
    public static func receipt(from result: [String: Any]) -> AnswerReceipt? {
        switch result["status"] as? String {
        case "resolved": return .resolved
        case "already_resolved": return .alreadyResolved
        default: return nil
        }
    }
}
