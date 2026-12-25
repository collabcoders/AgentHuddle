import XCTest
#if canImport(HuddleCore)
@testable import HuddleCore
#else
@testable import Agent_Huddle
#endif

/// Lane `prompts`: `PromptRules` on both platforms, `PromptWatcher` on the Mac.
final class PromptTests: XCTestCase {
    private func agent(
        id: String = "a1", sessionId: String? = "s1", state: AgentState = .working, requests: [HuddleRequest] = []
    ) -> HuddleAgent {
        HuddleAgent(
            id: id, groupId: "g1", role: .developer, title: "Dev", statusLine: "Working",
            state: state, progress: nil, steps: [], terminal: nil, slackUrl: nil, requests: requests,
            updatedAt: 100, sessionId: sessionId
        )
    }

    private func feed(_ agents: [HuddleAgent]) -> HuddleFeed {
        HuddleFeed(version: 1, generatedAt: 100, groups: [HuddleGroup(id: "g1", title: "Project", slackUrl: nil, agents: agents)])
    }

    private func permissionRequest(
        id: String = "p1", agentId: String = "", sessionId: String? = "s1", createdAt: Double = 1, hasJobs: Bool = false
    ) -> HuddleRequest {
        HuddleRequest(id: id, agentId: agentId, kind: .permission, summary: "Bash: ls", detail: nil,
                      choices: ["once", "deny"], question: nil, multiSelect: false, hasJobs: hasJobs,
                      sessionId: sessionId, executionGeneration: 2, createdAt: createdAt)
    }

    private func questionRequest(
        id: String = "q1", agentId: String = "", sessionId: String? = "s1", createdAt: Double = 1
    ) -> HuddleRequest {
        HuddleRequest(id: id, agentId: agentId, kind: .question, summary: "Pick", detail: nil,
                      choices: ["A", "B"], question: "Pick", multiSelect: false, hasJobs: false,
                      sessionId: sessionId, executionGeneration: 2, createdAt: createdAt)
    }

    // MARK: - sessionIds(in:)

    func testSessionIdsCollectsEveryAgentsSessionIdWithoutDuplicates() {
        let f = feed([agent(id: "a1", sessionId: "s1"), agent(id: "a2", sessionId: "s1"), agent(id: "a3", sessionId: nil)])
        XCTAssertEqual(PromptRules.sessionIds(in: f), ["s1"])
    }

    // MARK: - merging(_:prompts:)

    func testMergingPlacesRequestsOnlyOnTheAgentWithThatSessionId() {
        let f = feed([agent(id: "a1", sessionId: "s1"), agent(id: "a2", sessionId: "s2")])
        let merged = PromptRules.merging(f, prompts: ["s1": [permissionRequest()]])
        let a1 = merged.groups[0].agents[0]
        let a2 = merged.groups[0].agents[1]
        XCTAssertEqual(a1.requests.map(\.id), ["p1"])
        XCTAssertEqual(a1.state, .needsPermission)
        XCTAssertTrue(a2.requests.isEmpty)
        XCTAssertEqual(a2.state, .working, "an agent without prompts stays as it was")
    }

    func testMergingStampsTheOwningAgentsIdOntoEachRequest() {
        let f = feed([agent(id: "dev-1", sessionId: "s1")])
        let merged = PromptRules.merging(f, prompts: ["s1": [permissionRequest(agentId: "")]])
        XCTAssertEqual(merged.groups[0].agents[0].requests[0].agentId, "dev-1")
    }

    func testMergingSortsOldestFirstAndQuestionBeatsPermissionForState() {
        let f = feed([agent(sessionId: "s1")])
        // A later permission and an earlier question for the same session: state follows the
        // OLDEST request, same convention as `AnsweredRequestFilter`/`DemoTeam`.
        let merged = PromptRules.merging(f, prompts: [
            "s1": [permissionRequest(id: "p1", createdAt: 5), questionRequest(id: "q1", createdAt: 1)],
        ])
        let requests = merged.groups[0].agents[0].requests
        XCTAssertEqual(requests.map(\.id), ["q1", "p1"], "oldest first")
        XCTAssertEqual(merged.groups[0].agents[0].state, .asksQuestion)
    }

    func testMergingWithNoPromptsAtAllReturnsTheFeedUnchanged() {
        let f = feed([agent(sessionId: "s1")])
        XCTAssertEqual(PromptRules.merging(f, prompts: [:]), f)
    }

    func testMergingIgnoresAnEmptyPromptListForASession() {
        let f = feed([agent(sessionId: "s1", state: .done)])
        let merged = PromptRules.merging(f, prompts: ["s1": []])
        XCTAssertEqual(merged, f, "an empty list is still \"no prompts\": the agent stays as it was")
    }

    func testMergingNeverDuplicatesOnASecondCall() {
        let f = feed([agent(sessionId: "s1")])
        let once = PromptRules.merging(f, prompts: ["s1": [permissionRequest()]])
        let twice = PromptRules.merging(once, prompts: ["s1": [permissionRequest()]])
        XCTAssertEqual(twice.groups[0].agents[0].requests.count, 1)
    }

    // MARK: - request(from:sessionId:receivedAt:)

    func testApprovalPromptMapsCommandToSummaryAndDescriptionWhyRunsOnToDetail() throws {
        let payload: [String: Any] = [
            "kind": "approval", "prompt_id": "p1", "execution_generation": 3,
            "command": "rm -rf /tmp/x", "description": "Deletes a temp dir",
            "why": "cleanup", "runs_on": "vps-1", "choices": ["once", "deny"],
        ]
        let request = try XCTUnwrap(PromptRules.request(from: payload, sessionId: "s1", receivedAt: 42))
        XCTAssertEqual(request.kind, .permission)
        XCTAssertEqual(request.summary, "rm -rf /tmp/x")
        XCTAssertEqual(request.detail, "Deletes a temp dir\nWhy: cleanup\nRuns on: vps-1")
        XCTAssertEqual(request.executionGeneration, 3)
        XCTAssertEqual(request.sessionId, "s1", "tagged with the ASKED session id, never a compressed reply's own")
        XCTAssertEqual(request.choices, ["once", "deny"])
        XCTAssertFalse(request.hasJobs)
    }

    func testApprovalPromptWithNoDescriptionWhyOrRunsOnHasNilDetail() throws {
        let payload: [String: Any] = ["kind": "approval", "prompt_id": "p1", "command": "ls", "choices": ["once", "deny"]]
        let request = try XCTUnwrap(PromptRules.request(from: payload, sessionId: "s1", receivedAt: 42))
        XCTAssertNil(request.detail)
    }

    func testApprovalPromptWithJobsSetsHasJobs() throws {
        let payload: [String: Any] = [
            "kind": "approval", "prompt_id": "p1", "command": "schedule x",
            "choices": ["once", "deny"], "jobs": [["index": 1, "name": "a", "summary": "b"]],
        ]
        let request = try XCTUnwrap(PromptRules.request(from: payload, sessionId: "s1", receivedAt: 42))
        XCTAssertTrue(request.hasJobs)
    }

    func testApprovalPromptWithEditIsTreatedLikeHasJobsSoOnlyDenyAndInSlackAreOffered() throws {
        let payload: [String: Any] = [
            "kind": "approval", "prompt_id": "p1", "command": "edit the schedule",
            "choices": ["once", "deny"], "edit": ["field": "value"],
        ]
        let request = try XCTUnwrap(PromptRules.request(from: payload, sessionId: "s1", receivedAt: 42))
        XCTAssertTrue(request.hasJobs, "an edit prompt can't be judged from one command line, same as a jobs card")
        XCTAssertFalse(AllowDenyRules.canAllow(request), "Allow is never offered for it, same seam as a jobs card")
        XCTAssertTrue(AllowDenyRules.canDeny(request))
    }

    func testClarifyPromptMapsQuestionAndMultiSelect() throws {
        let payload: [String: Any] = [
            "kind": "clarify", "prompt_id": "q1", "execution_generation": 5,
            "question": "Which env?", "choices": ["staging", "prod"], "multi_select": true,
        ]
        let request = try XCTUnwrap(PromptRules.request(from: payload, sessionId: "s1", receivedAt: 42))
        XCTAssertEqual(request.kind, .question)
        XCTAssertEqual(request.summary, "Which env?")
        XCTAssertEqual(request.question, "Which env?")
        XCTAssertTrue(request.multiSelect)
        XCTAssertEqual(request.choices, ["staging", "prod"])
    }

    func testUnknownKindMapsToUnknownNeverQuestionOrPermission() throws {
        let payload: [String: Any] = ["kind": "some_future_kind", "prompt_id": "x1", "command": "mystery"]
        let request = try XCTUnwrap(PromptRules.request(from: payload, sessionId: "s1", receivedAt: 42))
        XCTAssertEqual(request.kind, .unknown)
    }

    func testMissingKindAlsoMapsToUnknown() throws {
        let payload: [String: Any] = ["prompt_id": "x1"]
        let request = try XCTUnwrap(PromptRules.request(from: payload, sessionId: "s1", receivedAt: 42))
        XCTAssertEqual(request.kind, .unknown)
    }

    func testMissingPromptIdReturnsNilRatherThanAMalformedRequest() {
        XCTAssertNil(PromptRules.request(from: ["kind": "approval", "command": "ls"], sessionId: "s1", receivedAt: 42))
        XCTAssertNil(PromptRules.request(from: ["kind": "approval", "prompt_id": ""], sessionId: "s1", receivedAt: 42))
    }

    func testCreatedAtFallsBackToReceivedAtWhenTheWireOmitsIt() throws {
        // `_stamps` only stamps `created_at` for a prompt with a deadline.
        let noDeadline = try XCTUnwrap(PromptRules.request(from: ["kind": "clarify", "prompt_id": "q1", "question": "?"],
                                                            sessionId: "s1", receivedAt: 99))
        XCTAssertEqual(noDeadline.createdAt, 99)
        let withDeadline = try XCTUnwrap(PromptRules.request(
            from: ["kind": "clarify", "prompt_id": "q1", "question": "?", "created_at": 7],
            sessionId: "s1", receivedAt: 99))
        XCTAssertEqual(withDeadline.createdAt, 7, "the gateway's own stamp wins over the receive-time guess")
    }

    // MARK: - resumeOutcome(result:askedSessionId:receivedAt:)

    func testResumeOutcomeReadsLiveSessionIdSubscriptionIdAndPrompts() throws {
        let result: [String: Any] = [
            "session_id": "s1-resolved", "subscription_id": "sub-9",
            "prompts": [["kind": "approval", "prompt_id": "p1", "command": "ls", "choices": ["once", "deny"]]],
        ]
        let outcome = try XCTUnwrap(PromptRules.resumeOutcome(result: result, askedSessionId: "s1", receivedAt: 1))
        XCTAssertEqual(outcome.liveSessionId, "s1-resolved")
        XCTAssertEqual(outcome.subscriptionId, "sub-9")
        XCTAssertEqual(outcome.prompts.count, 1)
        XCTAssertEqual(outcome.prompts[0].sessionId, "s1", "tagged with the ASKED id, not the resolved one")
    }

    func testResumeOutcomeWithNoPromptsIsAnEmptyArrayNotNil() throws {
        let outcome = try XCTUnwrap(PromptRules.resumeOutcome(
            result: ["session_id": "s1", "subscription_id": "sub-1"], askedSessionId: "s1", receivedAt: 1))
        XCTAssertEqual(outcome.prompts, [])
    }

    func testResumeOutcomeIsNilWithoutBothIds() {
        XCTAssertNil(PromptRules.resumeOutcome(result: ["subscription_id": "sub-1"], askedSessionId: "s1", receivedAt: 1))
        XCTAssertNil(PromptRules.resumeOutcome(result: ["session_id": "s1"], askedSessionId: "s1", receivedAt: 1))
    }
}
