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

    func testCanSendIsFalseForPermissionRequests() {
        let request = HuddleRequest(id: "r3", agentId: "a1", kind: .permission, summary: "Bash: x", detail: nil,
                                     choices: ["once", "deny"], question: nil, multiSelect: false, hasJobs: false,
                                     sessionId: "s", executionGeneration: 1, createdAt: 0)
        XCTAssertFalse(RequestRules.canSend(request, picks: ["once"], otherAnswer: ""))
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
}
