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

    func testCommandIsLongUsesTheNewTenLineDefault() {
        // PM review (second follow-up): `commandIsLong` no longer takes a `wrapThreshold` char
        // count — replaced below by `estimatedWrappedLineCount`'s real word-wrap simulation.
        XCTAssertFalse(RequestRules.commandIsLong("short command"))
        XCTAssertFalse(RequestRules.commandIsLong(linesText(10)))
        XCTAssertTrue(RequestRules.commandIsLong(linesText(11)))
    }

    // MARK: - estimatedWrappedLineCount (PM review, second follow-up)
    // `wrapThreshold` (110 chars, sized for a 3-line collapse) under-counted almost every real
    // command once the collapse default became 10 lines — most real commands are well over 110
    // characters. Replaced with a real greedy word-wrap simulation at the panel's measured width
    // (40 characters/line, measured off the `long` snapshot's widest rendered line, ~41 chars),
    // shared by `CommandBlock` (the view) and this rule so both agree exactly.

    func testEstimatedWrappedLineCountOneLineForAShortCommand() {
        XCTAssertEqual(RequestRules.estimatedWrappedLineCount("docker compose up -d postgres"), 1)
    }

    func testEstimatedWrappedLineCountZeroForEmptyText() {
        XCTAssertEqual(RequestRules.estimatedWrappedLineCount(""), 0)
    }

    func testEstimatedWrappedLineCountNeverUndercountsRealWordWrap() {
        // CI's `long.png` (measured via screenshot): this exact command renders as 8 visual
        // lines at the panel's real width. Word-wrap leaves most lines short of the character
        // limit (it never splits a word to pack tighter), so the TRUE wrapped count is never
        // below a naive `ceil(length / charactersPerLine)` — a simulation that undercounted
        // would let a command through "short" when it still needs more screen space than
        // estimated. This proves the estimate matches (or exceeds) the real 8-line render on a
        // real, measured example, not just small synthetic strings.
        let longCommand = """
        Bash: cd /Users/demo/projects/cheat-sheet && npx markdownlint cheat-sheet.md --fix && git add -A && git commit -q -m "docs: finish the context-window and caching sections, with worked token-cost examples for each major provider" && git push origin HEAD:refs/heads/docs/cheat-sheet-tokens --force-with-lease
        """
        XCTAssertGreaterThanOrEqual(RequestRules.estimatedWrappedLineCount(longCommand), 8)
    }

    func testEstimatedWrappedLineCountOneOversizedWordFallsBackToCharacterWrap() {
        // SwiftUI's word-wrapping `Text` only breaks mid-word when a single word alone cannot
        // fit one line — the one case this simulation treats as a character-level `ceil`.
        XCTAssertEqual(RequestRules.estimatedWrappedLineCount(String(repeating: "x", count: 500)), 13)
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

    func testAllowBlockedByUnseenCommand300CharacterOneLinerNotBlocked() {
        // Real command text, not one unbroken word: 60 short words wrap to 8 estimated lines.
        let command = String(repeating: "echo ", count: 60)
        XCTAssertEqual(command.count, 300)
        XCTAssertFalse(RequestRules.allowBlockedByUnseenCommand(command, expanded: false))
    }

    func testAllowBlockedByUnseenCommandTenEstimatedWrappedLinesNotBlocked() {
        let command = Array(repeating: "alpha", count: 60).joined(separator: " ")
        XCTAssertEqual(RequestRules.estimatedWrappedLineCount(command), 10)
        XCTAssertFalse(RequestRules.allowBlockedByUnseenCommand(command, expanded: false))
    }

    func testAllowBlockedByUnseenCommandElevenEstimatedWrappedLinesBlocked() {
        let command = Array(repeating: "alpha", count: 61).joined(separator: " ")
        XCTAssertEqual(RequestRules.estimatedWrappedLineCount(command), 11)
        XCTAssertTrue(RequestRules.allowBlockedByUnseenCommand(command, expanded: false))
    }

    func testAllowBlockedByUnseenCommandFewRealLinesThatWrapPastTenBlocked() {
        // Only 3 real newlines, but each one alone wraps to 4 visual lines (12 total) — the
        // block must come from WRAPPING, not merely counting literal "\n"s.
        let oneLine = Array(repeating: "alpha", count: 20).joined(separator: " ")
        let command = [oneLine, oneLine, oneLine].joined(separator: "\n")
        XCTAssertEqual(RequestRules.estimatedWrappedLineCount(command), 12)
        XCTAssertTrue(RequestRules.allowBlockedByUnseenCommand(command, expanded: false))
    }

    func testAllowBlockedByUnseenCommandOneVeryLongWordBlocked() {
        XCTAssertTrue(RequestRules.allowBlockedByUnseenCommand(String(repeating: "x", count: 500), expanded: false))
    }

    func testAllowBlockedByUnseenCommandEmptyTextNotBlocked() {
        XCTAssertFalse(RequestRules.allowBlockedByUnseenCommand("", expanded: false))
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
