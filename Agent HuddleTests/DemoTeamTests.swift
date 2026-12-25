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

    func testPermissionVariantFitsIdeaScoutAsInTheVideo() {
        // Item 7 (brief) / frame 8: the permission card sits on Idea Scout in the video, not
        // Polish · Watch Videos (defect 14's earlier fix matched the command to the wrong row).
        let feed = DemoTeam.feed(now: now, variant: "permission")
        let requests = feed.groups.flatMap { $0.agents.flatMap(\.requests) }
        XCTAssertEqual(requests.count, 1)
        XCTAssertEqual(requests[0].agentId, "demo-video-2-dev-1", "the permission card must sit on Idea Scout's own developer")
        XCTAssertEqual(feed.groups[2].title, "Idea Scout")
        XCTAssertFalse(requests[0].summary.contains("hyperframes"), "the command must fit Idea Scout's own work, not Polish's render command")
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
        let dev = feed.groups[2].agents[1]
        XCTAssertEqual(dev.state, .needsPermission)
        XCTAssertNil(dev.workingSince)
    }

    // MARK: Round-2 brief item 5 — Polish · Watch Videos' checklist/terminal (frame 7)

    /// Frame 7's checklist, verbatim: six steps, two done, the spinner on `Render 01-hook.mp4`.
    func testPolishWatchVideosChecklistMatchesFrameSevenVerbatim() {
        let feed = DemoTeam.feed(now: now, variant: nil)
        let pm = feed.groups[0].agents[0]
        XCTAssertEqual(pm.steps.map(\.label), [
            "Read final-cut-transcript.md",
            "Write style-sheet.md",
            "Render 01-hook.mp4",
            "Render 02-problem.mp4",
            "Render 03-huddle.mp4",
            "Build CapCut project",
        ])
        XCTAssertEqual(pm.steps.filter { $0.state == .done }.count, 2)
        XCTAssertEqual(pm.steps.first { $0.state == .running }?.label, "Render 01-hook.mp4")
    }

    /// The old terminal rendered `03-huddle.mp4` while the spinner sat on `01-hook.mp4` — two
    /// different files for the "current command in flight". Our own addition (the terminal line)
    /// must agree with the checklist's own running step.
    func testPolishWatchVideosTerminalAgreesWithTheRunningStep() {
        let feed = DemoTeam.feed(now: now, variant: nil)
        let pm = feed.groups[0].agents[0]
        guard let runningLabel = pm.steps.first(where: { $0.state == .running })?.label, let terminal = pm.terminal else {
            return XCTFail("expected a running step and a terminal snapshot")
        }
        XCTAssertTrue(runningLabel.contains("01-hook.mp4"))
        XCTAssertTrue(terminal.command.contains("01-hook.mp4"), "terminal command must match the file the spinner is on")
    }

    // MARK: Round-2 brief item 7 — the question demo is the video's HOOK question, verbatim

    func testQuestionVariantUsesVideoVerbatimText() {
        let feed = DemoTeam.feed(now: now, variant: "question")
        let requests = feed.groups.flatMap { $0.agents.flatMap(\.requests) }
        XCTAssertEqual(requests.first?.agentId, "demo-video-1-dev-1", "the asker's row is Breakdown reel, as in the video")
        XCTAssertEqual(requests.first?.detail, "HOOK")
        XCTAssertEqual(requests.first?.question, "Which hook should I use?")
        XCTAssertEqual(requests.first?.choices, ["The pain one", "The number one", "The question one"])
    }

    // MARK: Round-2 brief item 6 — the four video rows land on the video's own colours

    /// Reimplements `Color.robotIndex`'s hash (`Components.swift`, SwiftUI/AppKit-only, so it
    /// can't be imported here) to confirm the demo PM ids land on blue/pink/orange/purple
    /// without depending on the colour rule itself changing.
    private func robotIndex(_ id: String, paletteSize: Int = 8) -> Int {
        var hash = 0
        for scalar in id.unicodeScalars {
            hash = (hash &* 31 &+ Int(scalar.value)) & 0xFFFF
        }
        return hash % paletteSize
    }

    func testFirstFourPmIdsHashToTheVideosColourOrder() {
        // Color.robotPalette order (Components.swift): 0 blue, 1 pink, 2 orange, 3 purple —
        // the video's own row colours, in that order.
        let feed = DemoTeam.feed(now: now, variant: nil)
        for (index, expectedSlot) in [0, 1, 2, 3].enumerated() {
            let pmId = feed.groups[index].agents[0].id
            XCTAssertEqual(robotIndex(pmId), expectedSlot, "group \(index)'s PM id should land on palette slot \(expectedSlot)")
        }
    }

    // MARK: Round-2 brief item 9 — the demo PM's title must not repeat the team header's title

    func testVideoRowPmTitleIsPmNotTheGroupTitle() {
        let feed = DemoTeam.feed(now: now, variant: nil)
        for index in DemoTeam.videoRows.indices {
            XCTAssertEqual(feed.groups[index].agents[0].title, "PM", "group \(index)")
        }
    }

    // MARK: PM review follow-up item 3 — the `very-long` command blocks Allow by default

    func testVeryLongVariantHasMoreThanTenLinesAndBlocksAllowByDefault() {
        let feed = DemoTeam.feed(now: now, variant: "very-long")
        let requests = feed.groups.flatMap { $0.agents.flatMap(\.requests) }
        XCTAssertEqual(requests.count, 1)
        let command = requests[0].summary
        let lineCount = command.split(separator: "\n", omittingEmptySubsequences: false).count
        XCTAssertGreaterThan(lineCount, 10, "must exceed CommandBlock's new 10-line default to actually exercise the Allow-blocking path")
        XCTAssertTrue(RequestRules.allowBlockedByUnseenCommand(command, expanded: false))
        XCTAssertFalse(RequestRules.allowBlockedByUnseenCommand(command, expanded: true), "Show all must unblock it")
    }

    // MARK: PM review second follow-up item 2 — `very-long`'s detail proves the description scroll

    func testVeryLongVariantDetailHasMoreThanSixLinesWithWhyAndRunsOn() {
        let feed = DemoTeam.feed(now: now, variant: "very-long")
        let detail = feed.groups.flatMap { $0.agents.flatMap(\.requests) }.first?.detail ?? ""
        let lineCount = detail.split(separator: "\n", omittingEmptySubsequences: false).count
        XCTAssertGreaterThan(lineCount, 6, "must exceed DescriptionBlock's 6-line scroll threshold")
        XCTAssertTrue(detail.contains("Why:"))
        XCTAssertTrue(detail.contains("Runs on:"))
    }
}
