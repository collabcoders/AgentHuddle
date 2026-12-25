#if canImport(HuddleCore)
import HuddleCore
#else
@testable import Agent_Huddle
#endif
import XCTest

/// Owned by the detail lane; seeded with real coverage of `DetailText`'s round-2 delegation to
/// `StatusText`. The detail lane extends this suite.
final class DetailTextTests: XCTestCase {
    func testHeaderSubtitleMatchesStatusText() {
        let agent = HuddleAgent(id: "a1", groupId: "g1", role: .developer, title: "Dev", statusLine: "x",
                                 state: .failed, progress: nil, steps: [], terminal: nil, slackUrl: nil, requests: [], updatedAt: 0)
        XCTAssertEqual(DetailText.headerSubtitle(for: agent), "failed")
    }

    func testStepLineIncludesStateAndLabel() {
        let step = HuddleStep(id: "s1", kind: .edit, label: "Write x.md", state: .running)
        XCTAssertEqual(DetailText.stepLine(step), "[running] Write x.md")
    }

    // MARK: - commandLine / outputLines (Terminal panel)

    func testCommandLinePrefixesWithDollar() {
        let snapshot = TerminalSnapshot(command: "ls", output: "")
        XCTAssertEqual(DetailText.commandLine(snapshot), "$ ls")
    }

    func testOutputLinesEmptyForEmptyOutput() {
        let snapshot = TerminalSnapshot(command: "ls", output: "")
        XCTAssertEqual(DetailText.outputLines(snapshot), [])
    }

    func testOutputLinesSingleLine() {
        let snapshot = TerminalSnapshot(command: "ls", output: "a.txt")
        XCTAssertEqual(DetailText.outputLines(snapshot), ["a.txt"])
    }

    func testOutputLinesTakesLastFiveOfMore() {
        let output = (1...8).map { "line \($0)" }.joined(separator: "\n")
        let snapshot = TerminalSnapshot(command: "build", output: output)
        XCTAssertEqual(DetailText.outputLines(snapshot), ["line 4", "line 5", "line 6", "line 7", "line 8"])
    }

    func testOutputLinesCustomLimit() {
        let output = (1...4).map { "line \($0)" }.joined(separator: "\n")
        let snapshot = TerminalSnapshot(command: "build", output: output)
        XCTAssertEqual(DetailText.outputLines(snapshot, limit: 2), ["line 3", "line 4"])
    }

    // MARK: - visibleSteps / hiddenEarlierLabel (checklist windowing)

    private func step(_ id: String, _ state: StepState) -> HuddleStep {
        HuddleStep(id: id, kind: .other, label: "Step \(id)", state: state)
    }

    func testVisibleStepsReturnsAllWhenUnderLimit() {
        let steps = (1...5).map { step("\($0)", .pending) }
        let result = DetailText.visibleSteps(steps, limit: 8)
        XCTAssertEqual(result.hiddenEarlier, 0)
        XCTAssertEqual(result.visible, steps)
    }

    func testVisibleStepsExactlyAtLimitReturnsAll() {
        let steps = (1...8).map { step("\($0)", .pending) }
        let result = DetailText.visibleSteps(steps, limit: 8)
        XCTAssertEqual(result.hiddenEarlier, 0)
        XCTAssertEqual(result.visible.count, 8)
    }

    func testVisibleStepsNoRunningStepShowsLastLimit() {
        // 12 steps, all done — nothing running, so we show the most recent `limit`.
        let steps = (1...12).map { step("\($0)", .done) }
        let result = DetailText.visibleSteps(steps, limit: 8)
        XCTAssertEqual(result.hiddenEarlier, 4)
        XCTAssertEqual(result.visible.map(\.id), (5...12).map { "\($0)" })
    }

    func testVisibleStepsCentersOnRunningStep() {
        // 12 steps, #8 (index 7) running, surrounded by done/pending.
        var steps = (1...12).map { step("\($0)", .done) }
        steps[7] = step("8", .running)
        for i in 8..<12 { steps[i] = step("\(i + 1)", .pending) }
        let result = DetailText.visibleSteps(steps, limit: 8)
        // Window must include the running step and be 8 wide, clamped to bounds.
        XCTAssertEqual(result.visible.count, 8)
        XCTAssertTrue(result.visible.contains { $0.state == .running })
        XCTAssertEqual(result.hiddenEarlier + result.visible.count <= steps.count, true)
    }

    func testVisibleStepsRunningNearStartClampsWindowToZero() {
        var steps = (1...12).map { step("\($0)", .pending) }
        steps[0] = step("1", .running)
        let result = DetailText.visibleSteps(steps, limit: 8)
        XCTAssertEqual(result.hiddenEarlier, 0)
        XCTAssertEqual(result.visible.first?.id, "1")
        XCTAssertEqual(result.visible.count, 8)
    }

    func testVisibleStepsRunningNearEndClampsWindowToTail() {
        var steps = (1...12).map { step("\($0)", .done) }
        steps[11] = step("12", .running)
        let result = DetailText.visibleSteps(steps, limit: 8)
        XCTAssertEqual(result.hiddenEarlier, 4)
        XCTAssertEqual(result.visible.last?.id, "12")
        XCTAssertEqual(result.visible.count, 8)
    }

    func testHiddenEarlierLabelFormat() {
        XCTAssertEqual(DetailText.hiddenEarlierLabel(4), "4 earlier")
        XCTAssertEqual(DetailText.hiddenEarlierLabel(1), "1 earlier")
    }
}
