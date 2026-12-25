#if canImport(HuddleCore)
import HuddleCore
#else
@testable import Agent_Huddle
#endif
import XCTest

/// Owned by the requests lane; seeded with real coverage of the round-2 contract rewrite
/// (`choices`/`question`/`multiSelect` on `HuddleRequest`, no more `HuddleQuestion`). The
/// requests lane extends this suite.
final class RequestRulesTests: XCTestCase {
    private func choiceRequest(choices: [String], multiSelect: Bool = false) -> HuddleRequest {
        HuddleRequest(id: "r1", agentId: "a1", kind: .question, summary: "Pick", detail: nil,
                      choices: choices, question: "Pick", multiSelect: multiSelect, hasJobs: false,
                      sessionId: "s", executionGeneration: 1, createdAt: 0)
    }

    private func openEndedRequest() -> HuddleRequest {
        HuddleRequest(id: "r2", agentId: "a1", kind: .question, summary: "Say more", detail: nil,
                      choices: [], question: "Say more", multiSelect: false, hasJobs: false,
                      sessionId: "s", executionGeneration: 1, createdAt: 0)
    }

    private func permissionRequest(choices: [String], hasJobs: Bool) -> HuddleRequest {
        HuddleRequest(id: "p1", agentId: "a1", kind: .permission, summary: "Bash: rm -rf /tmp/x", detail: nil,
                      choices: choices, question: nil, multiSelect: false, hasJobs: hasJobs,
                      sessionId: "s", executionGeneration: 1, createdAt: 0)
    }

    func testCanSendRequiresAPickOrFreeTextForChoiceQuestions() {
        let request = choiceRequest(choices: ["A", "B"])
        XCTAssertFalse(RequestRules.canSend(request, picks: [], otherAnswer: ""))
        XCTAssertTrue(RequestRules.canSend(request, picks: ["A"], otherAnswer: ""))
        XCTAssertTrue(RequestRules.canSend(request, picks: [], otherAnswer: "custom"))
    }

    func testCanSendRequiresFreeTextForOpenEndedQuestions() {
        let request = openEndedRequest()
        XCTAssertFalse(RequestRules.canSend(request, picks: [], otherAnswer: "  "))
        XCTAssertTrue(RequestRules.canSend(request, picks: [], otherAnswer: "a free answer"))
    }

    func testCanSendRequiresMoreThanWhitespaceEvenWithChoicesPresent() {
        let request = choiceRequest(choices: ["A", "B"])
        XCTAssertFalse(RequestRules.canSend(request, picks: [], otherAnswer: "   \n\t "))
    }

    func testCanSendIsFalseForPermissionRequests() {
        let request = HuddleRequest(id: "r3", agentId: "a1", kind: .permission, summary: "Bash: x", detail: nil,
                                     choices: ["once", "deny"], question: nil, multiSelect: false, hasJobs: false,
                                     sessionId: "s", executionGeneration: 1, createdAt: 0)
        XCTAssertFalse(RequestRules.canSend(request, picks: ["once"], otherAnswer: ""))
    }

    func testCanSendIgnoresAPickNoLongerInChoices() {
        let request = choiceRequest(choices: ["A", "B"])
        XCTAssertFalse(RequestRules.canSend(request, picks: ["Z"], otherAnswer: ""))
        XCTAssertTrue(RequestRules.canSend(request, picks: ["Z"], otherAnswer: "still works"))
        XCTAssertTrue(RequestRules.canSend(request, picks: ["Z", "A"], otherAnswer: ""))
    }

    func testBuildAnswerSingleSelectPrefersFreeTextOverPick() {
        let request = choiceRequest(choices: ["A", "B"])
        XCTAssertEqual(RequestRules.buildAnswer(request: request, picks: ["A"], otherAnswer: ""), .choice("A"))
        XCTAssertEqual(RequestRules.buildAnswer(request: request, picks: ["A"], otherAnswer: "custom"), .choice("custom"))
    }

    func testBuildAnswerMultiSelectJoinsPicksAndFreeTextInOrder() {
        let request = choiceRequest(choices: ["A", "B", "C"], multiSelect: true)
        let answer = RequestRules.buildAnswer(request: request, picks: ["C", "A"], otherAnswer: "extra")
        XCTAssertEqual(answer, .multiChoice(["A", "C", "extra"]))
    }

    func testBuildAnswerDropsAPickNoLongerInChoicesSingleSelect() {
        let request = choiceRequest(choices: ["A", "B"])
        XCTAssertEqual(RequestRules.buildAnswer(request: request, picks: ["Z"], otherAnswer: ""), .choice(""))
        XCTAssertEqual(RequestRules.buildAnswer(request: request, picks: ["Z", "A"], otherAnswer: ""), .choice("A"))
    }

    func testBuildAnswerDropsAPickNoLongerInChoicesMultiSelect() {
        let request = choiceRequest(choices: ["A", "B", "C"], multiSelect: true)
        let answer = RequestRules.buildAnswer(request: request, picks: ["Z", "C", "A"], otherAnswer: "")
        XCTAssertEqual(answer, .multiChoice(["A", "C"]))
    }

    func testTogglePickSingleSelectReplaces() {
        XCTAssertEqual(RequestRules.togglePick([], multiSelect: false, choice: "A"), ["A"])
        XCTAssertEqual(RequestRules.togglePick(["A"], multiSelect: false, choice: "A"), [])
        XCTAssertEqual(RequestRules.togglePick(["A"], multiSelect: false, choice: "B"), ["B"])
    }

    func testTogglePickMultiSelectAddsAndRemoves() {
        XCTAssertEqual(RequestRules.togglePick([], multiSelect: true, choice: "A"), ["A"])
        XCTAssertEqual(RequestRules.togglePick(["A"], multiSelect: true, choice: "A"), [])
        XCTAssertEqual(RequestRules.togglePick(["A"], multiSelect: true, choice: "B"), ["A", "B"])
    }

    func testChoiceIndexForKeyRespectsRangeAndCount() {
        XCTAssertEqual(RequestRules.choiceIndex(forKey: "1", choiceCount: 3), 0)
        XCTAssertEqual(RequestRules.choiceIndex(forKey: "3", choiceCount: 3), 2)
        XCTAssertNil(RequestRules.choiceIndex(forKey: "4", choiceCount: 3))
        XCTAssertNil(RequestRules.choiceIndex(forKey: "0", choiceCount: 3))
        XCTAssertNil(RequestRules.choiceIndex(forKey: "return", choiceCount: 3))
    }

    func testShowsAllowButtonRequiresOnceInChoicesAndNoJobs() {
        XCTAssertTrue(RequestRules.showsAllowButton(permissionRequest(choices: ["once", "deny"], hasJobs: false)))
        XCTAssertFalse(RequestRules.showsAllowButton(permissionRequest(choices: ["deny"], hasJobs: false)))
        XCTAssertFalse(RequestRules.showsAllowButton(permissionRequest(choices: ["once", "deny"], hasJobs: true)))
    }

    func testShowsDenyButtonRequiresDenyInChoicesRegardlessOfJobs() {
        XCTAssertTrue(RequestRules.showsDenyButton(permissionRequest(choices: ["once", "deny"], hasJobs: false)))
        XCTAssertTrue(RequestRules.showsDenyButton(permissionRequest(choices: ["deny"], hasJobs: true)))
        XCTAssertFalse(RequestRules.showsDenyButton(permissionRequest(choices: ["once"], hasJobs: false)))
    }

    func testJobsHintTextOnlyWhenHasJobs() {
        XCTAssertEqual(RequestRules.jobsHintText(permissionRequest(choices: ["deny"], hasJobs: true)), "Pick the jobs in Slack")
        XCTAssertNil(RequestRules.jobsHintText(permissionRequest(choices: ["once", "deny"], hasJobs: false)))
    }

    func testPermissionKeyHintsOmitKeysForAbsentButtons() {
        let both = permissionRequest(choices: ["once", "deny"], hasJobs: false)
        XCTAssertEqual(RequestRules.permissionKeyHints(both, queueCount: 1, allowBlocked: false), ["↩ Allow", "D Deny", "Esc Close"])

        let denyOnlyJobs = permissionRequest(choices: ["deny"], hasJobs: true)
        XCTAssertEqual(RequestRules.permissionKeyHints(denyOnlyJobs, queueCount: 3, allowBlocked: false), ["D Deny", "← → Switch", "Esc Close"])

        let neither = permissionRequest(choices: [], hasJobs: true)
        XCTAssertEqual(RequestRules.permissionKeyHints(neither, queueCount: 1, allowBlocked: false), ["Esc Close"])
    }

    func testQuestionKeyHintsOmitPickHintWithNoOptions() {
        let withChoices = choiceRequest(choices: ["A", "B", "C"])
        XCTAssertEqual(RequestRules.questionKeyHints(withChoices, queueCount: 1), ["1–3 Pick", "↩ Send", "Esc Close"])

        let openEnded = openEndedRequest()
        XCTAssertEqual(RequestRules.questionKeyHints(openEnded, queueCount: 2), ["↩ Send", "← → Switch", "Esc Close"])
    }

    func testCommandIsLongDetectsWrapOrNewlines() {
        XCTAssertFalse(RequestRules.commandIsLong("short command"))
        XCTAssertTrue(RequestRules.commandIsLong(String(repeating: "x", count: 111)))
        XCTAssertTrue(RequestRules.commandIsLong("one\ntwo\nthree\nfour"))
        XCTAssertFalse(RequestRules.commandIsLong("one\ntwo\nthree"))
    }

    // MARK: - allowBlockedByUnseenCommand / allowBlockedHintText (safety follow-up, PM review)
    // "a long command is cut after 3 lines while Allow is active and Return approves it, so he
    // could approve a part he has not seen" — Allow (and the Return key, HuddleStore's job at
    // the merge) must stay inactive on a long, still-collapsed command until he presses "Show
    // all"; Deny and "In Slack" are unaffected.

    private func linesText(_ count: Int) -> String {
        (1...count).map { "line \($0)" }.joined(separator: "\n")
    }

    func testAllowBlockedByUnseenCommandFalseForAShortCommand() {
        XCTAssertFalse(RequestRules.allowBlockedByUnseenCommand("docker compose up -d postgres", expanded: false))
    }

    func testAllowBlockedByUnseenCommandTrueForALongCollapsedCommand() {
        XCTAssertTrue(RequestRules.allowBlockedByUnseenCommand(linesText(12), expanded: false))
    }

    func testAllowBlockedByUnseenCommandFalseOnceExpanded() {
        XCTAssertFalse(RequestRules.allowBlockedByUnseenCommand(linesText(12), expanded: true))
    }

    func testAllowBlockedByUnseenCommandDefaultCollapsesAtTenLines() {
        XCTAssertFalse(RequestRules.allowBlockedByUnseenCommand(linesText(10), expanded: false), "exactly 10 lines must still fit the new default")
        XCTAssertTrue(RequestRules.allowBlockedByUnseenCommand(linesText(11), expanded: false))
    }

    func testAllowBlockedHintTextOnlyWhenBlocked() {
        XCTAssertEqual(RequestRules.allowBlockedHintText(linesText(12), expanded: false), "Show all to Allow")
        XCTAssertNil(RequestRules.allowBlockedHintText(linesText(12), expanded: true))
        XCTAssertNil(RequestRules.allowBlockedHintText("short command", expanded: false))
    }

    func testPermissionKeyHintsOmitsAllowHintWhileBlocked() {
        let request = permissionRequest(choices: ["once", "deny"], hasJobs: false)
        XCTAssertEqual(RequestRules.permissionKeyHints(request, queueCount: 1, allowBlocked: false), ["↩ Allow", "D Deny", "Esc Close"])
        XCTAssertEqual(RequestRules.permissionKeyHints(request, queueCount: 1, allowBlocked: true), ["D Deny", "Esc Close"], "no Return hint while Allow is blocked")
    }
}
