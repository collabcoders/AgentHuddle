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

    // MARK: Defect 14 — a request's command must fit the agent asking it

    func testPermissionVariantVideoRenderBelongsToPolishWatchVideos() {
        let feed = DemoTeam.feed(now: now, variant: "permission")
        let requests = feed.groups.flatMap { $0.agents.flatMap(\.requests) }
        XCTAssertEqual(requests.count, 1)
        XCTAssertEqual(requests[0].agentId, "demo-video-0-dev-1", "the render command must sit on Polish · Watch Videos's own developer")
        XCTAssertEqual(feed.groups[0].title, "Polish · Watch Videos")
    }

    func testQueueAndLongVariantsAttachToTheAgentTheyFit() {
        let queueFeed = DemoTeam.feed(now: now, variant: "queue")
        let queueRequests = queueFeed.groups.flatMap { $0.agents.flatMap(\.requests) }
        XCTAssertTrue(queueRequests.allSatisfy { $0.agentId == "demo-video-2-dev-1" }, "queue commands belong to Idea Scout's developer")

        let longFeed = DemoTeam.feed(now: now, variant: "long")
        let longRequests = longFeed.groups.flatMap { $0.agents.flatMap(\.requests) }
        XCTAssertEqual(longRequests.first?.agentId, "demo-video-3-dev-1", "the long command belongs to Cheat sheet · Tokens's developer")
    }

    /// Defect 14: a group's PM checklist/terminal must agree with its OWN row's header
    /// progress/status line — the old code gave every PM an identical "render the hook"
    /// checklist regardless of what its own row said it was doing.
    func testEveryPmsStepsAndTerminalMatchItsOwnRowTheme() {
        let feed = DemoTeam.feed(now: now, variant: nil)
        // Group 0 (Polish · Watch Videos, "Rendering animations") is the only row whose PM
        // checklist/terminal literally mentions rendering.
        let renderPms = feed.groups.prefix(4).filter { group in
            group.agents[0].terminal?.command.contains("hyperframes render") == true
        }
        XCTAssertEqual(renderPms.count, 1)
        XCTAssertEqual(renderPms.first?.title, "Polish · Watch Videos")
        // Every PM's checklist must differ from every other's (no shared generic template).
        let pmStepSets = feed.groups.prefix(4).map { Set($0.agents[0].steps.map(\.label)) }
        for i in 0..<pmStepSets.count {
            for j in (i + 1)..<pmStepSets.count {
                XCTAssertNotEqual(pmStepSets[i], pmStepSets[j], "PM steps for row \(i) and \(j) must not be identical")
            }
        }
    }

    // MARK: Defect 14 — real-looking member names, not "Dev 1"

    func testMembersHaveRealLookingDistinctNames() {
        let feed = DemoTeam.feed(now: now, variant: nil)
        let memberTitles = DemoTeam.videoRows.indices.map { feed.groups[$0].agents[1].title }
        XCTAssertEqual(Set(memberTitles).count, memberTitles.count, "every member needs its own distinct name")
        for title in memberTitles {
            XCTAssertNotEqual(title, "Dev 1")
            XCTAssertTrue(title.contains("·"), "name should read like 'Dev · Captions', not a bare role")
        }
    }

    // MARK: Defect 14 — workingSince set for working agents only

    func testWorkingSinceIsSetOnlyForWorkingAgents() {
        let feed = DemoTeam.feed(now: now, variant: nil)
        for group in feed.groups {
            for agent in group.agents {
                if agent.state == .working {
                    XCTAssertNotNil(agent.workingSince, "\(agent.id) is working and needs workingSince")
                    XCTAssertLessThan(agent.workingSince!, now, "workingSince must be in the past")
                } else {
                    XCTAssertNil(agent.workingSince, "\(agent.id) is \(agent.state) and must not have workingSince")
                }
            }
        }
    }

    func testWorkingSinceClearsOnceARequestArrives() {
        let feed = DemoTeam.feed(now: now, variant: "permission")
        let dev = feed.groups[0].agents[1]
        XCTAssertEqual(dev.state, .needsPermission)
        XCTAssertNil(dev.workingSince)
    }
}
