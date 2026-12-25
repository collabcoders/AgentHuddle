import Foundation

/// Sends answers over the gateway's `/api/ws` (`docs/design/answer-path.md`). No-op stub: the
/// answer lane adds the real `URLSessionWebSocketTask` connection and reconnect handling; this
/// pins the `RequestResponder` conformance `HuddleStore` is constructed with.
final class AnswerSocket: RequestResponder {
    func respond(to request: HuddleRequest, with answer: RequestAnswer) async throws {
        // no-op stub: builds the frame to prove the call site compiles end to end, sends nothing yet.
        _ = AnswerFrames.frame(for: request, answer: answer)
    }
}
