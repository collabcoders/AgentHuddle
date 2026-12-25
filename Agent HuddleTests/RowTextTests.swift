#if canImport(HuddleCore)
import HuddleCore
#else
@testable import Agent_Huddle
#endif
import XCTest

/// Owned by the list lane; seeded with real coverage of `RowText`'s round-2 delegation to
/// `StatusText` (lower-case, video-verbatim strings). The list lane extends this suite.
final class RowTextTests: XCTestCase {
    private func agent(state: AgentState, requests: [HuddleRequest] = []) -> HuddleAgent {
        HuddleAgent(id: "a1", groupId: "g1", role: .developer, title: "Dev", statusLine: "custom",
                    state: state, progress: nil, steps: [], terminal: nil, slackUrl: nil, requests: requests, updatedAt: 0)
    }

    func testSubtitleMatchesStatusTextLowerCase() {
        let request = HuddleRequest(id: "r1", agentId: "a1", kind: .permission, summary: "Bash: x", detail: nil,
                                     choices: ["once", "deny"], question: nil, multiSelect: false, hasJobs: false,
                                     sessionId: "s", executionGeneration: 1, createdAt: 0)
        XCTAssertEqual(RowText.subtitle(for: agent(state: .needsPermission, requests: [request])), "needs permission")
        XCTAssertEqual(RowText.subtitle(for: agent(state: .working)), "custom")
    }

    func testGroupSubtitleUsesPmFirst() {
        let pm = agent(state: .working)
        let group = HuddleGroup(id: "g1", title: "G", slackUrl: nil, agents: [pm])
        XCTAssertEqual(RowText.groupSubtitle(for: group), "custom")
    }

    func testMemberCountBadge() {
        let group = HuddleGroup(id: "g1", title: "G", slackUrl: nil, agents: [agent(state: .working), agent(state: .idle)])
        XCTAssertEqual(RowText.memberCountBadge(group), "2")
    }
}
