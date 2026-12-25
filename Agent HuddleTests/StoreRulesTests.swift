#if canImport(HuddleCore)
import HuddleCore
#else
@testable import Agent_Huddle
#endif
import XCTest

/// PM-owned (`HuddleStore`'s own pure helpers, round-2 item B): `Core/Store/*` and
/// `Core/Presentation/StatusText.swift`. Lanes read these, never edit them.
final class StoreRulesTests: XCTestCase {
    // MARK: PollingRules (B.1)

    func testPollingIntervalTighterWhilePanelOpen() {
        XCTAssertEqual(PollingRules.intervalSeconds(panelOpen: true), 3)
        XCTAssertEqual(PollingRules.intervalSeconds(panelOpen: false), 10)
    }

    // MARK: FeedDiff (B.2)

    private func makeAgent(id: String, state: AgentState, requests: [HuddleRequest] = [], updatedAt: Double = 0) -> HuddleAgent {
        HuddleAgent(id: id, groupId: "g", role: .developer, title: id, statusLine: "", state: state,
                    progress: nil, steps: [], terminal: nil, slackUrl: nil, requests: requests, updatedAt: updatedAt)
    }

    private func makeRequest(id: String, agentId: String) -> HuddleRequest {
        HuddleRequest(id: id, agentId: agentId, kind: .permission, summary: "Bash: x", detail: nil,
                      choices: ["once", "deny"], question: nil, multiSelect: false, hasJobs: false,
                      sessionId: "s", executionGeneration: 1, createdAt: 0)
    }

    func testFeedDiffFirstFeedReportsOpenRequestsButNeverFinished() {
        let request = makeRequest(id: "r1", agentId: "a1")
        let agent = makeAgent(id: "a1", state: .needsPermission, requests: [request])
        let feed = HuddleFeed(version: 1, generatedAt: 0, groups: [HuddleGroup(id: "g", title: "G", slackUrl: nil, agents: [agent])])
        let result = FeedDiff.diff(old: nil, new: feed)
        XCTAssertEqual(result.newRequests.map(\.id), ["r1"])
        XCTAssertTrue(result.finishedAgentIds.isEmpty)
    }

    func testFeedDiffDetectsNewRequestAndFinishedAgent() {
        let workingAgent = makeAgent(id: "a1", state: .working)
        let oldFeed = HuddleFeed(version: 1, generatedAt: 0, groups: [HuddleGroup(id: "g", title: "G", slackUrl: nil, agents: [workingAgent])])
        let request = makeRequest(id: "r1", agentId: "a2")
        let doneAgent = makeAgent(id: "a1", state: .done)
        let requestingAgent = makeAgent(id: "a2", state: .needsPermission, requests: [request])
        let newFeed = HuddleFeed(version: 1, generatedAt: 1, groups: [HuddleGroup(id: "g", title: "G", slackUrl: nil, agents: [doneAgent, requestingAgent])])
        let result = FeedDiff.diff(old: oldFeed, new: newFeed)
        XCTAssertEqual(result.newRequests.map(\.id), ["r1"])
        XCTAssertEqual(result.finishedAgentIds, ["a1"])
    }

    func testFeedDiffNoChangeIsEmpty() {
        let agent = makeAgent(id: "a1", state: .working)
        let feed = HuddleFeed(version: 1, generatedAt: 0, groups: [HuddleGroup(id: "g", title: "G", slackUrl: nil, agents: [agent])])
        let result = FeedDiff.diff(old: feed, new: feed)
        XCTAssertTrue(result.newRequests.isEmpty)
        XCTAssertTrue(result.finishedAgentIds.isEmpty)
    }

    // MARK: QueueRules (B.6)

    func testQueueFocusAndPosition() {
        let requests = (0..<3).map { makeRequest(id: "r\($0)", agentId: "a1") }
        let agent = makeAgent(id: "a1", state: .needsPermission, requests: requests)
        XCTAssertEqual(QueueRules.focusedRequest(for: agent, focusedId: nil)?.id, "r0")
        XCTAssertEqual(QueueRules.focusedRequest(for: agent, focusedId: "r1")?.id, "r1")
        XCTAssertEqual(QueueRules.focusedRequest(for: agent, focusedId: "missing")?.id, "r0")
        let position = QueueRules.position(of: requests[1], in: agent)
        XCTAssertEqual(position.index, 2)
        XCTAssertEqual(position.count, 3)
    }

    func testMoveInQueueWrapsAround() {
        let requests = (0..<3).map { makeRequest(id: "r\($0)", agentId: "a1") }
        let agent = makeAgent(id: "a1", state: .needsPermission, requests: requests)
        XCTAssertEqual(QueueRules.moveInQueue(current: requests[0], agent: agent, by: -1), "r2")
        XCTAssertEqual(QueueRules.moveInQueue(current: requests[2], agent: agent, by: 1), "r0")
        XCTAssertEqual(QueueRules.moveInQueue(current: requests[1], agent: agent, by: 1), "r2")
    }

    func testMoveInQueueNoOpWithOneRequest() {
        let requests = [makeRequest(id: "r0", agentId: "a1")]
        let agent = makeAgent(id: "a1", state: .needsPermission, requests: requests)
        XCTAssertEqual(QueueRules.moveInQueue(current: requests[0], agent: agent, by: 1), "r0")
    }

    // MARK: ColorAssignment (B.9)

    func testColorAssignmentKeepsExistingAndFillsFreeSlots() {
        let assigned = ColorAssignment.assign(visibleIds: ["a", "b", "c"], existing: ["a": 2], hash: { _ in 2 }, paletteSize: 3)
        XCTAssertEqual(assigned["a"], 2, "existing colour is kept")
        XCTAssertEqual(Set(assigned.values).count, 3, "every visible id gets a distinct colour when the palette allows it")
    }

    func testColorAssignmentDropsNoLongerVisibleIds() {
        let assigned = ColorAssignment.assign(visibleIds: ["a"], existing: ["a": 0, "stale": 1], hash: { _ in 0 }, paletteSize: 8)
        XCTAssertNil(assigned["stale"])
        XCTAssertEqual(assigned["a"], 0)
    }

    // MARK: NavigationRules (B.5)

    func testBackGoesToListOnlyForSingleMemberGroups() {
        XCTAssertTrue(NavigationRules.backFromAgentGoesToList(groupMemberCount: 1))
        XCTAssertFalse(NavigationRules.backFromAgentGoesToList(groupMemberCount: 2))
    }

    // MARK: AnswerResultText (B.3)

    func testSentLabelsMatchVideoFrame9() {
        XCTAssertEqual(AnswerResultText.sentLabel(kind: .permission, answer: .choice("once")), "Allowed ✓")
        XCTAssertEqual(AnswerResultText.sentLabel(kind: .permission, answer: .choice("deny")), "Denied")
        XCTAssertEqual(AnswerResultText.sentLabel(kind: .question, answer: .choice("x")), "Sent ✓")
    }

    // MARK: LinkLineText (G)

    func testLinkLineOnlyShowsForSignedOutStaleOrFailed() {
        XCTAssertNil(LinkLineText.line(for: .demo))
        XCTAssertNil(LinkLineText.line(for: .connecting))
        XCTAssertNil(LinkLineText.line(for: .live))
        XCTAssertEqual(LinkLineText.line(for: .signedOut), "Not signed in")
        XCTAssertEqual(LinkLineText.line(for: .failed(message: "network down")), "network down")
        XCTAssertNotNil(LinkLineText.line(for: .stale(since: 0)))
    }

    func testLinkLineButtonLabels() {
        XCTAssertEqual(LinkLineText.buttonLabel(for: .signedOut), "Sign in")
        XCTAssertEqual(LinkLineText.buttonLabel(for: .stale(since: 0)), "Retry")
        XCTAssertEqual(LinkLineText.buttonLabel(for: .failed(message: "x")), "Retry")
        XCTAssertNil(LinkLineText.buttonLabel(for: .live))
    }

    func testRowAgeOnlyAfterThreshold() {
        XCTAssertNil(LinkLineText.rowAge(updatedAt: 100, now: 110))
        XCTAssertEqual(LinkLineText.rowAge(updatedAt: 0, now: 45), "45s old")
        XCTAssertEqual(LinkLineText.rowAge(updatedAt: 0, now: 125), "2m old")
        XCTAssertEqual(LinkLineText.rowAge(updatedAt: 0, now: 7200), "2h old")
    }

    // MARK: StatusText (E)

    func testStatusTextLowercaseVerbatimFromVideo() {
        let request = makeRequest(id: "r1", agentId: "a1")
        let permissionAgent = makeAgent(id: "a1", state: .needsPermission, requests: [request])
        XCTAssertEqual(StatusText.subtitle(for: permissionAgent), "needs permission")
        let questionRequest = HuddleRequest(id: "r2", agentId: "a2", kind: .question, summary: "?", detail: nil,
                                             choices: [], question: "?", multiSelect: false, hasJobs: false,
                                             sessionId: nil, executionGeneration: nil, createdAt: 0)
        let questionAgent = makeAgent(id: "a2", state: .asksQuestion, requests: [questionRequest])
        XCTAssertEqual(StatusText.subtitle(for: questionAgent), "asks a question")
        XCTAssertEqual(StatusText.subtitle(for: makeAgent(id: "a3", state: .done)), "done")
        XCTAssertEqual(StatusText.subtitle(for: makeAgent(id: "a4", state: .failed)), "failed")
        XCTAssertEqual(StatusText.subtitle(for: makeAgent(id: "a5", state: .idle)), "idle")
    }
}
