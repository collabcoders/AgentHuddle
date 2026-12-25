import Foundation

/// Builds the gateway's `/api/ws` JSON-RPC frames for answering a request (answer lane owns
/// this file; `docs/design/answer-path.md`). Frames are plain JSON values (`[String: Any]`) so
/// this file has no dependency on whichever socket/encoding library `App/Answer` ends up using.
public enum AnswerFrames {
    public static func approvalRespond(request: HuddleRequest, allow: Bool, note: String?) -> [String: Any] {
        [
            "jsonrpc": "2.0",
            "method": "approval.respond",
            "params": [
                "prompt_id": request.id,
                "session_id": request.sessionId ?? "",
                "execution_generation": request.executionGeneration ?? 0,
                "allow": allow,
                "note": note ?? NSNull(),
            ],
        ]
    }

    public static func clarifyRespond(request: HuddleRequest, picks: [String: [String]]) -> [String: Any] {
        [
            "jsonrpc": "2.0",
            "method": "clarify.respond",
            "params": [
                "prompt_id": request.id,
                "session_id": request.sessionId ?? "",
                "execution_generation": request.executionGeneration ?? 0,
                "answers": picks,
            ],
        ]
    }

    /// Picks the right frame shape for any `RequestAnswer`.
    public static func frame(for request: HuddleRequest, answer: RequestAnswer) -> [String: Any] {
        switch answer {
        case .allow:
            return approvalRespond(request: request, allow: true, note: nil)
        case .deny(let note):
            return approvalRespond(request: request, allow: false, note: note)
        case .answers(let picks):
            return clarifyRespond(request: request, picks: picks)
        }
    }
}
