#if canImport(HuddleCore)
import HuddleCore
#else
@testable import Agent_Huddle
#endif
import XCTest

/// Owned by the answer lane; seeded with real coverage of the round-2 contract rewrite
/// (real `approval.respond`/`clarify.respond` shapes, missing-id validation, multi-select
/// encoding). The answer lane extends this suite with `App/Answer` socket coverage.
final class AnswerTests: XCTestCase {
    private func permissionRequest(sessionId: String? = "s1", generation: Int? = 2) -> HuddleRequest {
        HuddleRequest(id: "p1", agentId: "a1", kind: .permission, summary: "Bash: x", detail: nil,
                      choices: ["once", "deny", "session", "always"], question: nil, multiSelect: false, hasJobs: false,
                      sessionId: sessionId, executionGeneration: generation, createdAt: 0)
    }

    private func questionRequest(multiSelect: Bool = false, sessionId: String? = "s1", generation: Int? = 2) -> HuddleRequest {
        HuddleRequest(id: "q1", agentId: "a1", kind: .question, summary: "Pick", detail: nil,
                      choices: ["A", "B"], question: "Pick", multiSelect: multiSelect, hasJobs: false,
                      sessionId: sessionId, executionGeneration: generation, createdAt: 0)
    }

    func testApprovalRespondShapeMatchesCanonicalApprovalParams() throws {
        let frame = try AnswerFrames.approvalRespond(request: permissionRequest(), choice: "deny", rpcId: 7)
        XCTAssertEqual(frame["jsonrpc"] as? String, "2.0")
        XCTAssertEqual(frame["id"] as? Int, 7)
        XCTAssertEqual(frame["method"] as? String, "approval.respond")
        let params = try XCTUnwrap(frame["params"] as? [String: Any])
        XCTAssertEqual(params["session_id"] as? String, "s1")
        XCTAssertEqual(params["execution_generation"] as? Int, 2)
        XCTAssertEqual(params["prompt_id"] as? String, "p1")
        XCTAssertEqual(params["choice"] as? String, "deny")
        XCTAssertNil(params["allow"])
        XCTAssertNil(params["note"])
    }

    func testClarifyRespondShapeMatchesClarifyRespondParams() throws {
        let frame = try AnswerFrames.clarifyRespond(request: questionRequest(), answer: "A", rpcId: 1)
        XCTAssertEqual(frame["method"] as? String, "clarify.respond")
        let params = try XCTUnwrap(frame["params"] as? [String: Any])
        XCTAssertEqual(params["answer"] as? String, "A")
        XCTAssertNil(params["answers"])
    }

    func testMultiSelectEncodingIsAJsonArrayString() {
        let encoded = AnswerFrames.encodeMultiSelect(["staging", "prod", "staging"])
        XCTAssertEqual(encoded, "[\"staging\",\"prod\"]")
    }

    func testFrameDispatchesPermissionAndQuestionCorrectly() throws {
        let permissionFrame = try AnswerFrames.frame(for: permissionRequest(), answer: .choice("once"), rpcId: 1)
        XCTAssertEqual(permissionFrame["method"] as? String, "approval.respond")
        let questionFrame = try AnswerFrames.frame(for: questionRequest(multiSelect: true), answer: .multiChoice(["A"]), rpcId: 2)
        XCTAssertEqual(questionFrame["method"] as? String, "clarify.respond")
        let params = try XCTUnwrap(questionFrame["params"] as? [String: Any])
        XCTAssertEqual(params["answer"] as? String, "[\"A\"]")
    }

    func testMissingSessionIdIsAVisibleFailureNeverSentAsEmptyString() {
        XCTAssertThrowsError(try AnswerFrames.approvalRespond(request: permissionRequest(sessionId: nil), choice: "once", rpcId: 1)) {
            XCTAssertEqual($0 as? AnswerFrameError, .missingSessionId)
        }
        XCTAssertThrowsError(try AnswerFrames.approvalRespond(request: permissionRequest(sessionId: ""), choice: "once", rpcId: 1)) {
            XCTAssertEqual($0 as? AnswerFrameError, .missingSessionId)
        }
    }

    func testMissingExecutionGenerationIsAVisibleFailureNeverSentAsZero() {
        XCTAssertThrowsError(try AnswerFrames.approvalRespond(request: permissionRequest(generation: nil), choice: "once", rpcId: 1)) {
            XCTAssertEqual($0 as? AnswerFrameError, .missingExecutionGeneration)
        }
    }

    func testUnsupportedCombinationThrows() {
        XCTAssertThrowsError(try AnswerFrames.frame(for: permissionRequest(), answer: .multiChoice(["x"]), rpcId: 1)) {
            XCTAssertEqual($0 as? AnswerFrameError, .unsupportedCombination)
        }
    }
}
