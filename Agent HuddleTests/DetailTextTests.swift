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

    func testTerminalLinesOmitsEmptyOutput() {
        let snapshot = TerminalSnapshot(command: "ls", output: "")
        XCTAssertEqual(DetailText.terminalLines(snapshot), ["$ ls"])
        let withOutput = TerminalSnapshot(command: "ls", output: "a.txt")
        XCTAssertEqual(DetailText.terminalLines(withOutput), ["$ ls", "a.txt"])
    }
}
