#if canImport(HuddleCore)
import HuddleCore
#else
@testable import Agent_Huddle
#endif
import XCTest

/// Owned by the feed lane; seeded with real coverage of the round-2 dismissal upgrade
/// (`GroupingRules`'s `dismissedAt: [String: Double]`, item B.4). The feed lane extends this
/// suite with `Core/Feed`/polling coverage.
final class FeedTests: XCTestCase {
    private func agent(id: String, state: AgentState, requests: [HuddleRequest] = [], updatedAt: Double = 0) -> HuddleAgent {
        HuddleAgent(id: id, groupId: "g", role: .developer, title: id, statusLine: "", state: state,
                    progress: nil, steps: [], terminal: nil, slackUrl: nil, requests: requests, updatedAt: updatedAt)
    }

    private func request(id: String, agentId: String) -> HuddleRequest {
        HuddleRequest(id: id, agentId: agentId, kind: .permission, summary: "Bash: x", detail: nil,
                      choices: ["once", "deny"], question: nil, multiSelect: false, hasJobs: false,
                      sessionId: "s", executionGeneration: 1, createdAt: 0)
    }

    func testDismissedAgentDisappearsImmediately() {
        let a = agent(id: "a1", state: .working, updatedAt: 100)
        XCTAssertTrue(GroupingRules.isDismissed(a, dismissedAt: ["a1": 100]))
    }

    func testDismissedAgentReturnsOnceWorkingAfterDismissal() {
        let a = agent(id: "a1", state: .working, updatedAt: 150)
        XCTAssertFalse(GroupingRules.isDismissed(a, dismissedAt: ["a1": 100]))
    }

    func testDismissedAgentReturnsWithAnOpenRequest() {
        let a = agent(id: "a1", state: .idle, requests: [request(id: "r1", agentId: "a1")], updatedAt: 50)
        XCTAssertFalse(GroupingRules.isDismissed(a, dismissedAt: ["a1": 100]))
    }

    func testDismissedIdleAgentStaysHidden() {
        let a = agent(id: "a1", state: .idle, updatedAt: 50)
        XCTAssertTrue(GroupingRules.isDismissed(a, dismissedAt: ["a1": 100]))
    }

    func testVisibleAgentsFiltersTeamScreenToo() {
        let group = HuddleGroup(id: "g1", title: "G", slackUrl: nil, agents: [
            agent(id: "pm", state: .working, updatedAt: 10),
            agent(id: "dev", state: .idle, updatedAt: 10),
        ])
        let visible = GroupingRules.visibleAgents(group, dismissedAt: ["dev": 100])
        XCTAssertEqual(visible.map(\.id), ["pm"])
    }

    func testGroupHiddenWhenEveryAgentIndividuallyDismissed() {
        let group = HuddleGroup(id: "g1", title: "G", slackUrl: nil, agents: [agent(id: "pm", state: .idle, updatedAt: 10)])
        let feed = HuddleFeed(version: 1, generatedAt: 0, groups: [group])
        XCTAssertTrue(GroupingRules.visibleGroups(feed, dismissedAt: ["pm": 100]).isEmpty)
    }

    func testOrderedGroupsPutsAttentionFirst() {
        let quiet = HuddleGroup(id: "quiet", title: "Quiet", slackUrl: nil, agents: [agent(id: "a1", state: .working, updatedAt: 0)])
        let asking = HuddleGroup(id: "asking", title: "Asking", slackUrl: nil,
                                  agents: [agent(id: "a2", state: .needsPermission, requests: [request(id: "r1", agentId: "a2")])])
        let feed = HuddleFeed(version: 1, generatedAt: 0, groups: [quiet, asking])
        XCTAssertEqual(GroupingRules.orderedGroups(feed, dismissedAt: [:]).map(\.id), ["asking", "quiet"])
    }

    func testDoneEarlierAndRecentGroupsPartitionByThreshold() {
        let recent = HuddleGroup(id: "recent", title: "R", slackUrl: nil, agents: [agent(id: "a1", state: .done, updatedAt: 9000)])
        let old = HuddleGroup(id: "old", title: "O", slackUrl: nil, agents: [agent(id: "a2", state: .done, updatedAt: 0)])
        let groups = [recent, old]
        XCTAssertEqual(GroupingRules.doneEarlierGroups(groups, now: 9000).map(\.id), ["old"])
        XCTAssertEqual(GroupingRules.recentGroups(groups, now: 9000).map(\.id), ["recent"])
    }
}
