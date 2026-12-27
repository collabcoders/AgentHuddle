#if canImport(HuddleCore)
import HuddleCore
#else
@testable import Agent_Huddle
#endif
import XCTest

final class MascotRulesTests: XCTestCase {
    private func agent(
        id: String, groupId: String = "g1", title: String = "A", state: AgentState = .idle,
        requests: [HuddleRequest] = [], updatedAt: Double = 0, workingSince: Double? = nil
    ) -> HuddleAgent {
        HuddleAgent(
            id: id, groupId: groupId, role: .developer, title: title, statusLine: "", state: state,
            progress: nil, steps: [], terminal: nil, slackUrl: nil, requests: requests,
            updatedAt: updatedAt, workingSince: workingSince
        )
    }

    private func request(id: String, agentId: String, createdAt: Double) -> HuddleRequest {
        HuddleRequest(
            id: id, agentId: agentId, kind: .permission, summary: "do it", detail: nil,
            choices: ["once", "deny"], question: nil, multiSelect: false, hasJobs: false,
            sessionId: nil, executionGeneration: nil, createdAt: createdAt
        )
    }

    private func feed(groups: [HuddleGroup]) -> HuddleFeed {
        HuddleFeed(version: 1, generatedAt: 0, groups: groups)
    }

    private func group(_ id: String, _ agents: [HuddleAgent]) -> HuddleGroup {
        HuddleGroup(id: id, title: id, slackUrl: nil, agents: agents)
    }

    func testEmptyFeedIsTheNeutralDimRobot() {
        let mascot = MascotRules.mascot(for: feed(groups: []), dismissedAt: [:])
        XCTAssertNil(mascot.agentId)
        XCTAssertEqual(mascot.mood, .still)
    }

    func testRequestBeatsWorking() {
        let working = agent(id: "w", state: .working, updatedAt: 10, workingSince: 5)
        let asking = agent(id: "a", state: .needsPermission, requests: [request(id: "r1", agentId: "a", createdAt: 1)], updatedAt: 9)
        let g = group("g1", [working, asking])
        let mascot = MascotRules.mascot(for: feed(groups: [g]), dismissedAt: [:])
        XCTAssertEqual(mascot.agentId, "a")
        XCTAssertEqual(mascot.mood, .asking)
    }

    func testAmongRequestsTheOldestWins() {
        let later = agent(id: "later", requests: [request(id: "r2", agentId: "later", createdAt: 20)])
        let earlier = agent(id: "earlier", requests: [request(id: "r1", agentId: "earlier", createdAt: 10)])
        let g = group("g1", [later, earlier])
        let mascot = MascotRules.mascot(for: feed(groups: [g]), dismissedAt: [:])
        XCTAssertEqual(mascot.agentId, "earlier")
        XCTAssertEqual(mascot.mood, .asking)
    }

    func testTwoWorkingLatestWorkingSinceWins() {
        let early = agent(id: "early", state: .working, updatedAt: 100, workingSince: 10)
        let late = agent(id: "late", state: .working, updatedAt: 100, workingSince: 50)
        let g = group("g1", [early, late])
        let mascot = MascotRules.mascot(for: feed(groups: [g]), dismissedAt: [:])
        XCTAssertEqual(mascot.agentId, "late")
        XCTAssertEqual(mascot.mood, .jumping)
    }

    func testNilWorkingSinceCountsAsOldest() {
        let nilSince = agent(id: "nilSince", state: .working, updatedAt: 100, workingSince: nil)
        let known = agent(id: "known", state: .working, updatedAt: 100, workingSince: -1000)
        let g = group("g1", [nilSince, known])
        let mascot = MascotRules.mascot(for: feed(groups: [g]), dismissedAt: [:])
        XCTAssertEqual(mascot.agentId, "known")
    }

    func testTiedWorkingSinceKeepsFeedOrder() {
        let first = agent(id: "first", state: .working, updatedAt: 1, workingSince: 5)
        let second = agent(id: "second", state: .working, updatedAt: 1, workingSince: 5)
        let g = group("g1", [first, second])
        let mascot = MascotRules.mascot(for: feed(groups: [g]), dismissedAt: [:])
        XCTAssertEqual(mascot.agentId, "first")
    }

    func testNoneWorkingLatestFinishedWinsFailedCounts() {
        let oldDone = agent(id: "oldDone", state: .done, updatedAt: 10)
        let newFailed = agent(id: "newFailed", state: .failed, updatedAt: 50)
        let g = group("g1", [oldDone, newFailed])
        let mascot = MascotRules.mascot(for: feed(groups: [g]), dismissedAt: [:])
        XCTAssertEqual(mascot.agentId, "newFailed")
        XCTAssertEqual(mascot.mood, .still)
    }

    func testOldFinishedGroupStillFound() {
        // Finished long ago (an hour+), would collapse into "done earlier" on the list — the
        // mascot still finds it, since it isn't limited to `recentGroups`.
        let doneLongAgo = agent(id: "old", state: .done, updatedAt: 1)
        let g = group("g1", [doneLongAgo])
        let mascot = MascotRules.mascot(for: feed(groups: [g]), dismissedAt: [:])
        XCTAssertEqual(mascot.agentId, "old")
    }

    func testOtherwiseMostRecentlyUpdatedAgent() {
        let idleOld = agent(id: "idleOld", state: .idle, updatedAt: 1)
        let idleNew = agent(id: "idleNew", state: .idle, updatedAt: 99)
        let g = group("g1", [idleOld, idleNew])
        let mascot = MascotRules.mascot(for: feed(groups: [g]), dismissedAt: [:])
        XCTAssertEqual(mascot.agentId, "idleNew")
        XCTAssertEqual(mascot.mood, .still)
    }

    func testCrossedOffAgentIsSkipped() {
        let crossedOff = agent(id: "gone", state: .working, updatedAt: 100, workingSince: 100)
        let g = group("g1", [crossedOff])
        let mascot = MascotRules.mascot(for: feed(groups: [g]), dismissedAt: ["gone": 200])
        XCTAssertNil(mascot.agentId)
    }

    func testCrossedOffAgentWithANewRequestShows() {
        let crossedOffButAsking = agent(
            id: "back", requests: [request(id: "r1", agentId: "back", createdAt: 300)], updatedAt: 300
        )
        let g = group("g1", [crossedOffButAsking])
        let mascot = MascotRules.mascot(for: feed(groups: [g]), dismissedAt: ["back": 200])
        XCTAssertEqual(mascot.agentId, "back")
        XCTAssertEqual(mascot.mood, .asking)
    }

    func testOrderInTheFeedDoesNotMatterExceptForTies() {
        let early = agent(id: "early", state: .working, updatedAt: 100, workingSince: 10)
        let late = agent(id: "late", state: .working, updatedAt: 100, workingSince: 50)
        let reordered = group("g1", [late, early])
        let mascot = MascotRules.mascot(for: feed(groups: [reordered]), dismissedAt: [:])
        XCTAssertEqual(mascot.agentId, "late")
    }
}
