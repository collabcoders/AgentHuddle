#if canImport(HuddleCore)
import HuddleCore
#else
@testable import Agent_Huddle
#endif
import XCTest

final class DemoTeamTests: XCTestCase {
    private let now: Double = 1_766_700_000

    func testDefaultVariantHasEightGroups() {
        for variant in [nil, "1"] {
            let feed = DemoTeam.feed(now: now, variant: variant)
            XCTAssertEqual(feed.groups.count, 8, "variant \(String(describing: variant))")
            XCTAssertEqual(feed.version, 1)
            XCTAssertEqual(feed.generatedAt, now)
        }
    }

    func testDefaultVariantMatchesVideoRowsVerbatim() {
        let feed = DemoTeam.feed(now: now, variant: nil)
        for (index, row) in DemoTeam.videoRows.enumerated() {
            let group = feed.groups[index]
            XCTAssertEqual(group.title, row.title)
            let pm = group.agents.first { $0.role == .pm }
            XCTAssertEqual(pm?.statusLine, row.statusLine)
            XCTAssertEqual(pm?.progress?.displayString, "\(row.completed)/\(row.total) \(row.label)")
        }
    }

    func testDefaultVariantHasFailedIdleAndTwoDoneEarlier() {
        let feed = DemoTeam.feed(now: now, variant: nil)
        let states = feed.groups.flatMap { $0.agents.map(\.state) }
        XCTAssertTrue(states.contains(.failed))
        XCTAssertTrue(states.contains(.idle))
        let doneOverHourAgo = feed.groups.filter { group in
            group.agents.allSatisfy { $0.state == .done && (now - $0.updatedAt) > 3600 }
        }
        XCTAssertEqual(doneOverHourAgo.count, 2)
    }

    /// Round 2 (item F.1): members must NOT be a copy of their PM's progress/steps/terminal.
    func testMembersHaveTheirOwnDistinctProgressAndStepsFromTheirPm() {
        let feed = DemoTeam.feed(now: now, variant: nil)
        for index in DemoTeam.videoRows.indices {
            let group = feed.groups[index]
            let pm = group.agents[0]
            let member = group.agents[1]
            XCTAssertNotEqual(pm.progress, member.progress, "group \(index)")
            XCTAssertNotEqual(pm.steps, member.steps, "group \(index)")
            XCTAssertNotEqual(pm.terminal, member.terminal, "group \(index)")
            XCTAssertFalse(member.steps.isEmpty, "group \(index)")
            XCTAssertNotNil(member.progress, "group \(index)")
        }
    }

    func testEveryGroupHasPmFirstAndAtLeastOneMember() {
        for variant in [nil, "1", "permission", "question", "queue", "long"] {
            let feed = DemoTeam.feed(now: now, variant: variant)
            for group in feed.groups {
                XCTAssertFalse(group.agents.isEmpty, "variant \(String(describing: variant))")
                XCTAssertEqual(group.agents.first?.role, .pm, "variant \(String(describing: variant))")
                XCTAssertTrue(group.agents.count <= 5, "variant \(String(describing: variant))")
            }
        }
    }

    func testEmptyVariantHasNoGroups() {
        let feed = DemoTeam.feed(now: now, variant: "empty")
        XCTAssertTrue(feed.groups.isEmpty)
    }

    /// Round 2 (item F.1): the attention variants must show the full four-row (well, 8-group)
    /// list, not a list of one group — the video never collapses the list down to show a card.
    func testAttentionVariantsShowTheFullEightGroupList() {
        for variant in ["permission", "question", "queue", "long"] {
            let feed = DemoTeam.feed(now: now, variant: variant)
            XCTAssertEqual(feed.groups.count, 8, "variant \(variant)")
        }
    }

    func testPermissionVariantHasOnePermissionRequestWithGatewayChoices() {
        let feed = DemoTeam.feed(now: now, variant: "permission")
        let requests = feed.groups.flatMap { $0.agents.flatMap(\.requests) }
        XCTAssertEqual(requests.count, 1)
        XCTAssertEqual(requests[0].kind, .permission)
        XCTAssertTrue(requests[0].summary.hasPrefix("Bash:"))
        XCTAssertTrue(requests[0].choices.contains("deny"))
        XCTAssertNil(requests[0].question)
        XCTAssertFalse(requests[0].hasJobs)
    }

    func testQuestionVariantHasOneQuestionWithChoices() {
        let feed = DemoTeam.feed(now: now, variant: "question")
        let requests = feed.groups.flatMap { $0.agents.flatMap(\.requests) }
        XCTAssertEqual(requests.count, 1)
        XCTAssertEqual(requests[0].kind, .question)
        XCTAssertNotNil(requests[0].question)
        XCTAssertEqual(requests[0].choices.count, 3)
        XCTAssertFalse(requests[0].multiSelect)
    }

    func testQueueVariantHasThreeQueuedRequests() {
        let feed = DemoTeam.feed(now: now, variant: "queue")
        let requests = feed.groups.flatMap { $0.agents.flatMap(\.requests) }
        XCTAssertEqual(requests.count, 3)
        XCTAssertEqual(Set(requests.map(\.id)).count, 3, "ids must be distinct")
    }

    func testLongVariantCommandIsLong() {
        let feed = DemoTeam.feed(now: now, variant: "long")
        let requests = feed.groups.flatMap { $0.agents.flatMap(\.requests) }
        XCTAssertEqual(requests.count, 1)
        XCTAssertGreaterThan(requests[0].summary.count, 110)
    }

    func testFeedIsDeterministicForSameNow() {
        let a = DemoTeam.feed(now: now, variant: nil)
        let b = DemoTeam.feed(now: now, variant: nil)
        XCTAssertEqual(a, b)
    }
}
