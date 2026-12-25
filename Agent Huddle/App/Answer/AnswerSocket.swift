import Foundation

enum AnswerSocketError: LocalizedError, Equatable {
    case notImplemented

    var errorDescription: String? { "Answering is not available yet" }
}

/// Sends answers over the gateway's `/api/ws` (`docs/design/answer-path.md`). No-op stub: the
/// answer lane adds the real `URLSessionWebSocketTask` connection, reconnect-with-backoff, and
/// matching `{status, prompt_id}` replies back to the request that sent them via the JSON-RPC
/// `id` this file already assigns (`PromptResponseResult`,
/// `/opt/hermes/tui_gateway/contracts/canonical.py:498-500`). Builds and validates the real
/// frame today (so a missing `session_id`/`execution_generation` already surfaces as a thrown
/// error end to end); sends nothing over the wire yet.
final class AnswerSocket: RequestResponder {
    private var nextRpcId = 1
    private let lock = NSLock()

    func respond(to request: HuddleRequest, with answer: RequestAnswer) async throws -> AnswerReceipt {
        let rpcId = allocateRpcId()
        _ = try AnswerFrames.frame(for: request, answer: answer, rpcId: rpcId)
        // Stub: nothing is sent yet, so it must fail. Returning here would show "Allowed ✓" for an
        // answer the gateway never received.
        throw AnswerSocketError.notImplemented
    }

    private func allocateRpcId() -> Int {
        lock.lock()
        defer { lock.unlock() }
        let id = nextRpcId
        nextRpcId += 1
        return id
    }
}
