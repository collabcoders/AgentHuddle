#if canImport(HuddleCore)
import HuddleCore
#else
@testable import Agent_Huddle
#endif
import XCTest

/// Owned by the list lane; seeded with real coverage of `RowText`'s round-2 delegation to
/// `StatusText` (lower-case, video-verbatim strings). The list lane extends this suite.
final class RowTextTests: XCTestCase {
    private func agent(id: String = "a1", title: String = "Dev", state: AgentState,
                        progress: HuddleProgress? = nil, requests: [HuddleRequest] = []) -> HuddleAgent {
        HuddleAgent(id: id, groupId: "g1", role: .developer, title: title, statusLine: "custom",
                    state: state, progress: progress, steps: [], terminal: nil, slackUrl: nil, requests: requests, updatedAt: 0)
    }

    private func permissionRequest(agentId: String = "a1") -> HuddleRequest {
        HuddleRequest(id: "r1", agentId: agentId, kind: .permission, summary: "Bash: x", detail: nil,
                      choices: ["once", "deny"], question: nil, multiSelect: false, hasJobs: false,
                      sessionId: "s", executionGeneration: 1, createdAt: 0)
    }

    func testSubtitleMatchesStatusTextLowerCase() {
        let request = permissionRequest()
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

    // MARK: - groupStatus (brief: "Status line order")

    func testGroupStatusPrefersAskingMemberOverPmStep() {
        let pm = agent(id: "pm", title: "PM", state: .working)
        let dev = agent(id: "dev", title: "Dev", state: .needsPermission, requests: [permissionRequest(agentId: "dev")])
        let status = RowText.groupStatus(pm: pm, askingAgent: dev, outcomeLabel: nil)
        XCTAssertEqual(status.text, "needs permission")
        XCTAssertEqual(status.tone, .lime)
    }

    func testGroupStatusFallsBackToOutcomeLabelThenPmStep() {
        let pm = agent(id: "pm", title: "PM", state: .working)
        let withOutcome = RowText.groupStatus(pm: pm, askingAgent: nil, outcomeLabel: "Allowed \u{2713}")
        XCTAssertEqual(withOutcome.text, "Allowed \u{2713}")
        XCTAssertEqual(withOutcome.tone, .lime)

        let withNeither = RowText.groupStatus(pm: pm, askingAgent: nil, outcomeLabel: nil)
        XCTAssertEqual(withNeither.text, "custom")
        XCTAssertEqual(withNeither.tone, .normal)
    }

    func testGroupStatusMutesFailedPmRed() {
        let pm = agent(id: "pm", title: "PM", state: .failed)
        let status = RowText.groupStatus(pm: pm, askingAgent: nil, outcomeLabel: nil)
        XCTAssertEqual(status.text, "failed")
        XCTAssertEqual(status.tone, .failed)
    }

    // MARK: - memberStatus

    func testMemberStatusPrefersOwnRequestThenOutcomeThenState() {
        let asking = agent(state: .needsPermission, requests: [permissionRequest()])
        XCTAssertEqual(RowText.memberStatus(for: asking, outcomeLabel: nil).tone, .lime)
        XCTAssertEqual(RowText.memberStatus(for: asking, outcomeLabel: nil).text, "needs permission")

        let answered = agent(state: .working)
        let withOutcome = RowText.memberStatus(for: answered, outcomeLabel: "Denied")
        XCTAssertEqual(withOutcome.text, "Denied")
        XCTAssertEqual(withOutcome.tone, .lime)

        let failed = agent(state: .failed)
        let failedStatus = RowText.memberStatus(for: failed, outcomeLabel: nil)
        XCTAssertEqual(failedStatus.text, "failed")
        XCTAssertEqual(failedStatus.tone, .failed)

        let idle = agent(state: .idle)
        XCTAssertEqual(RowText.memberStatus(for: idle, outcomeLabel: nil).tone, .normal)
    }

    // MARK: - barRepeatsStateWord (brief: never show the state word twice)

    func testBarRepeatsStateWordTrueForGenericTerminalAndRequestStates() {
        XCTAssertTrue(RowText.barRepeatsStateWord(agent(state: .failed)))
        XCTAssertTrue(RowText.barRepeatsStateWord(agent(state: .idle)))
        XCTAssertTrue(RowText.barRepeatsStateWord(agent(state: .done)))
        XCTAssertTrue(RowText.barRepeatsStateWord(agent(state: .needsPermission, requests: [permissionRequest()])))
        XCTAssertTrue(RowText.barRepeatsStateWord(agent(state: .asksQuestion)))
    }

    func testBarRepeatsStateWordFalseForWorkingOrRealProgress() {
        XCTAssertFalse(RowText.barRepeatsStateWord(agent(state: .working)))
        let withProgress = agent(state: .failed, progress: HuddleProgress(completed: 3, total: 5, label: "Drafting", percent: nil))
        XCTAssertFalse(RowText.barRepeatsStateWord(withProgress))
    }

    func testGroupBarRepeatsStateWordOnlyWhenPmOwnsTheStatusLine() {
        let failedPm = agent(id: "pm", state: .failed)
        XCTAssertTrue(RowText.groupBarRepeatsStateWord(pm: failedPm, askingAgent: nil, outcomeLabel: nil))
        let dev = agent(id: "dev", state: .needsPermission, requests: [permissionRequest(agentId: "dev")])
        XCTAssertFalse(RowText.groupBarRepeatsStateWord(pm: failedPm, askingAgent: dev, outcomeLabel: nil))
        XCTAssertFalse(RowText.groupBarRepeatsStateWord(pm: failedPm, askingAgent: nil, outcomeLabel: "Allowed \u{2713}"))
    }

    func testMemberBarRepeatsStateWordFalseWhenOutcomeShown() {
        let idleAgent = agent(state: .idle)
        XCTAssertTrue(RowText.memberBarRepeatsStateWord(idleAgent, outcomeLabel: nil))
        XCTAssertFalse(RowText.memberBarRepeatsStateWord(idleAgent, outcomeLabel: "Sent \u{2713}"))
    }

    // MARK: - navigation / header

    func testGroupTapOpensAgentDirectlyOnlyForSingleMember() {
        XCTAssertTrue(RowText.groupTapOpensAgentDirectly(memberCount: 1))
        XCTAssertFalse(RowText.groupTapOpensAgentDirectly(memberCount: 2))
        XCTAssertFalse(RowText.groupTapOpensAgentDirectly(memberCount: 0))
    }

    func testAnyBusyTrueOnlyWhenSomeAgentIsWorking() {
        let busyFeed = HuddleFeed(version: 1, generatedAt: 0, groups: [
            HuddleGroup(id: "g1", title: "G", slackUrl: nil, agents: [agent(state: .idle), agent(id: "a2", state: .working)])
        ])
        XCTAssertTrue(RowText.anyBusy(busyFeed))

        let idleFeed = HuddleFeed(version: 1, generatedAt: 0, groups: [
            HuddleGroup(id: "g1", title: "G", slackUrl: nil, agents: [agent(state: .idle), agent(id: "a2", state: .done)])
        ])
        XCTAssertFalse(RowText.anyBusy(idleFeed))
    }
}
