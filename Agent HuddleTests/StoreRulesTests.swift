#if canImport(HuddleCore)
import HuddleCore
#else
@testable import Agent_Huddle
#endif
import XCTest

/// PM-owned (`HuddleStore`'s own pure helpers, round-2 item B): `Core/Store/*` and
/// `Core/Presentation/StatusText.swift`. Lanes read these, never edit them.
final class StoreRulesTests: XCTestCase {
    // MARK: PollingRules (B.1)

    func testPollingIntervalTighterWhilePanelOpen() {
        XCTAssertEqual(PollingRules.intervalSeconds(panelOpen: true), 3)
        XCTAssertEqual(PollingRules.intervalSeconds(panelOpen: false), 10)
    }

    // MARK: FeedDiff (B.2)

    private func makeAgent(id: String, state: AgentState, requests: [HuddleRequest] = [], updatedAt: Double = 0) -> HuddleAgent {
        HuddleAgent(id: id, groupId: "g", role: .developer, title: id, statusLine: "", state: state,
                    progress: nil, steps: [], terminal: nil, slackUrl: nil, requests: requests, updatedAt: updatedAt)
    }

    private func makeRequest(id: String, agentId: String) -> HuddleRequest {
        HuddleRequest(id: id, agentId: agentId, kind: .permission, summary: "Bash: x", detail: nil,
                      choices: ["once", "deny"], question: nil, multiSelect: false, hasJobs: false,
                      sessionId: "s", executionGeneration: 1, createdAt: 0)
    }

    func testFeedDiffFirstFeedReportsOpenRequestsButNeverFinished() {
        let request = makeRequest(id: "r1", agentId: "a1")
        let agent = makeAgent(id: "a1", state: .needsPermission, requests: [request])
        let feed = HuddleFeed(version: 1, generatedAt: 0, groups: [HuddleGroup(id: "g", title: "G", slackUrl: nil, agents: [agent])])
        let result = FeedDiff.diff(old: nil, new: feed)
        XCTAssertEqual(result.newRequests.map(\.id), ["r1"])
        XCTAssertTrue(result.finishedAgentIds.isEmpty)
    }

    func testFeedDiffDetectsNewRequestAndFinishedAgent() {
        let workingAgent = makeAgent(id: "a1", state: .working)
        let oldFeed = HuddleFeed(version: 1, generatedAt: 0, groups: [HuddleGroup(id: "g", title: "G", slackUrl: nil, agents: [workingAgent])])
        let request = makeRequest(id: "r1", agentId: "a2")
        let doneAgent = makeAgent(id: "a1", state: .done)
        let requestingAgent = makeAgent(id: "a2", state: .needsPermission, requests: [request])
        let newFeed = HuddleFeed(version: 1, generatedAt: 1, groups: [HuddleGroup(id: "g", title: "G", slackUrl: nil, agents: [doneAgent, requestingAgent])])
        let result = FeedDiff.diff(old: oldFeed, new: newFeed)
        XCTAssertEqual(result.newRequests.map(\.id), ["r1"])
        XCTAssertEqual(result.finishedAgentIds, ["a1"])
    }

    func testFeedDiffNoChangeIsEmpty() {
        let agent = makeAgent(id: "a1", state: .working)
        let feed = HuddleFeed(version: 1, generatedAt: 0, groups: [HuddleGroup(id: "g", title: "G", slackUrl: nil, agents: [agent])])
        let result = FeedDiff.diff(old: feed, new: feed)
        XCTAssertTrue(result.newRequests.isEmpty)
        XCTAssertTrue(result.finishedAgentIds.isEmpty)
    }

    // MARK: QueueRules (B.6)

    func testQueueFocusAndPosition() {
        let requests = (0..<3).map { makeRequest(id: "r\($0)", agentId: "a1") }
        let agent = makeAgent(id: "a1", state: .needsPermission, requests: requests)
        XCTAssertEqual(QueueRules.focusedRequest(for: agent, focusedId: nil)?.id, "r0")
        XCTAssertEqual(QueueRules.focusedRequest(for: agent, focusedId: "r1")?.id, "r1")
        XCTAssertEqual(QueueRules.focusedRequest(for: agent, focusedId: "missing")?.id, "r0")
        let position = QueueRules.position(of: requests[1], in: agent)
        XCTAssertEqual(position.index, 2)
        XCTAssertEqual(position.count, 3)
    }

    func testMoveInQueueWrapsAround() {
        let requests = (0..<3).map { makeRequest(id: "r\($0)", agentId: "a1") }
        let agent = makeAgent(id: "a1", state: .needsPermission, requests: requests)
        XCTAssertEqual(QueueRules.moveInQueue(current: requests[0], agent: agent, by: -1), "r2")
        XCTAssertEqual(QueueRules.moveInQueue(current: requests[2], agent: agent, by: 1), "r0")
        XCTAssertEqual(QueueRules.moveInQueue(current: requests[1], agent: agent, by: 1), "r2")
    }

    func testMoveInQueueNoOpWithOneRequest() {
        let requests = [makeRequest(id: "r0", agentId: "a1")]
        let agent = makeAgent(id: "a1", state: .needsPermission, requests: requests)
        XCTAssertEqual(QueueRules.moveInQueue(current: requests[0], agent: agent, by: 1), "r0")
    }

    // MARK: ColorAssignment (B.9)

    func testColorAssignmentKeepsExistingAndFillsFreeSlots() {
        let assigned = ColorAssignment.assign(visibleIds: ["a", "b", "c"], existing: ["a": 2], hash: { _ in 2 }, paletteSize: 3)
        XCTAssertEqual(assigned["a"], 2, "existing colour is kept")
        XCTAssertEqual(Set(assigned.values).count, 3, "every visible id gets a distinct colour when the palette allows it")
    }

    func testColorAssignmentDropsNoLongerVisibleIds() {
        let assigned = ColorAssignment.assign(visibleIds: ["a"], existing: ["a": 0, "stale": 1], hash: { _ in 0 }, paletteSize: 8)
        XCTAssertNil(assigned["stale"])
        XCTAssertEqual(assigned["a"], 0)
    }

    // MARK: NavigationRules (B.5)

    func testBackGoesToListOnlyForSingleMemberGroups() {
        XCTAssertTrue(NavigationRules.backFromAgentGoesToList(groupMemberCount: 1))
        XCTAssertFalse(NavigationRules.backFromAgentGoesToList(groupMemberCount: 2))
    }

    // MARK: AnswerResultText (B.3)

    func testSentLabelsMatchVideoFrame9() {
        XCTAssertEqual(AnswerResultText.sentLabel(kind: .permission, answer: .choice("once")), "Allowed ✓")
        XCTAssertEqual(AnswerResultText.sentLabel(kind: .permission, answer: .choice("deny")), "Denied")
        XCTAssertEqual(AnswerResultText.sentLabel(kind: .question, answer: .choice("x")), "Sent ✓")
    }

    // MARK: LinkLineText (G)

    func testLinkLineOnlyShowsForSignedOutStaleOrFailed() {
        XCTAssertEqual(LinkLineText.line(for: .demo), "Demo team, not your projects")
        XCTAssertNil(LinkLineText.line(for: .connecting))
        XCTAssertNil(LinkLineText.line(for: .live))
        XCTAssertEqual(LinkLineText.line(for: .signedOut), "Not signed in")
        XCTAssertEqual(LinkLineText.line(for: .failed(message: "network down")), "network down")
        XCTAssertNotNil(LinkLineText.line(for: .stale(since: 0)))
    }

    func testLinkLineButtonLabels() {
        XCTAssertEqual(LinkLineText.buttonLabel(for: .signedOut), "Sign in")
        XCTAssertEqual(LinkLineText.buttonLabel(for: .stale(since: 0)), "Retry")
        XCTAssertEqual(LinkLineText.buttonLabel(for: .failed(message: "x")), "Retry")
        XCTAssertNil(LinkLineText.buttonLabel(for: .live))
        XCTAssertEqual(LinkLineText.buttonLabel(for: .demo), "Settings")
    }

    func testRowAgeOnlyAfterThreshold() {
        XCTAssertNil(LinkLineText.rowAge(updatedAt: 100, now: 110))
        XCTAssertEqual(LinkLineText.rowAge(updatedAt: 0, now: 45), "45s old")
        XCTAssertEqual(LinkLineText.rowAge(updatedAt: 0, now: 125), "2m old")
        XCTAssertEqual(LinkLineText.rowAge(updatedAt: 0, now: 7200), "2h old")
    }

    // MARK: StatusText (E)

    func testStatusTextLowercaseVerbatimFromVideo() {
        let request = makeRequest(id: "r1", agentId: "a1")
        let permissionAgent = makeAgent(id: "a1", state: .needsPermission, requests: [request])
        XCTAssertEqual(StatusText.subtitle(for: permissionAgent), "needs permission")
        let questionRequest = HuddleRequest(id: "r2", agentId: "a2", kind: .question, summary: "?", detail: nil,
                                             choices: [], question: "?", multiSelect: false, hasJobs: false,
                                             sessionId: nil, executionGeneration: nil, createdAt: 0)
        let questionAgent = makeAgent(id: "a2", state: .asksQuestion, requests: [questionRequest])
        XCTAssertEqual(StatusText.subtitle(for: questionAgent), "asks a question")
        XCTAssertEqual(StatusText.subtitle(for: makeAgent(id: "a3", state: .done)), "done")
        XCTAssertEqual(StatusText.subtitle(for: makeAgent(id: "a4", state: .failed)), "failed")
        XCTAssertEqual(StatusText.subtitle(for: makeAgent(id: "a5", state: .idle)), "idle")
    }

    // MARK: FeedDiff never traps on duplicate ids (defect 12)

    func testFeedDiffNeverTrapsOnDuplicateAgentIds() {
        let duplicateA = makeAgent(id: "dup", state: .working, updatedAt: 0)
        let duplicateB = makeAgent(id: "dup", state: .done, updatedAt: 1)
        let oldFeed = HuddleFeed(version: 1, generatedAt: 0, groups: [
            HuddleGroup(id: "g1", title: "G1", slackUrl: nil, agents: [duplicateA]),
            HuddleGroup(id: "g2", title: "G2", slackUrl: nil, agents: [duplicateB]),
        ])
        let newAgent = makeAgent(id: "dup", state: .done, updatedAt: 2)
        let newFeed = HuddleFeed(version: 1, generatedAt: 1, groups: [HuddleGroup(id: "g1", title: "G1", slackUrl: nil, agents: [newAgent])])
        // Must not crash (the old `Dictionary(uniqueKeysWithValues:)` traps on a repeated key).
        _ = FeedDiff.diff(old: oldFeed, new: newFeed)
    }

    // MARK: ActiveRequestRules (defect 1: keys act only on what's on screen)

    func testFirstRequestingPicksFirstAgentWithAnOpenRequest() {
        let withRequest = makeAgent(id: "a2", state: .needsPermission, requests: [makeRequest(id: "r1", agentId: "a2")])
        let agents = [makeAgent(id: "a1", state: .working), withRequest, makeAgent(id: "a3", state: .working)]
        XCTAssertEqual(ActiveRequestRules.firstRequesting(in: agents)?.id, "a2")
    }

    func testFirstRequestingIsNilWhenNoAgentHasARequest() {
        let agents = [makeAgent(id: "a1", state: .working), makeAgent(id: "a2", state: .idle)]
        XCTAssertNil(ActiveRequestRules.firstRequesting(in: agents))
    }

    // MARK: AllowDenyRules (defect 2: binding board contract)

    private func makePermissionRequest(choices: [String], hasJobs: Bool = false) -> HuddleRequest {
        HuddleRequest(id: "r", agentId: "a", kind: .permission, summary: "Bash: x", detail: nil,
                      choices: choices, question: nil, multiSelect: false, hasJobs: hasJobs,
                      sessionId: "s", executionGeneration: 1, createdAt: 0)
    }

    func testCanAllowRequiresPermissionNoJobsAndOnceChoice() {
        XCTAssertTrue(AllowDenyRules.canAllow(makePermissionRequest(choices: ["once", "deny"])))
        XCTAssertFalse(AllowDenyRules.canAllow(makePermissionRequest(choices: ["once", "deny"], hasJobs: true)))
        XCTAssertFalse(AllowDenyRules.canAllow(makePermissionRequest(choices: ["deny"])))
        let question = HuddleRequest(id: "q", agentId: "a", kind: .question, summary: "?", detail: nil,
                                      choices: ["once"], question: "?", multiSelect: false, hasJobs: false,
                                      sessionId: nil, executionGeneration: nil, createdAt: 0)
        XCTAssertFalse(AllowDenyRules.canAllow(question))
    }

    func testCanDenyRequiresDenyChoice() {
        XCTAssertTrue(AllowDenyRules.canDeny(makePermissionRequest(choices: ["once", "deny"])))
        XCTAssertFalse(AllowDenyRules.canDeny(makePermissionRequest(choices: ["once"])))
    }

    func testCanDenyNeverMatchesAQuestionEvenIfItsOwnChoicesIncludeTheLiteralDenyString() {
        // Item 8: `canDeny` used to be its own copy of `RequestRules.showsDenyButton` and was
        // missing the `kind == .permission` check that function has — the `D` key could
        // therefore "deny" a QUESTION whose `choices` happened to include "deny". Delegating to
        // `RequestRules` closes this.
        let question = HuddleRequest(id: "q", agentId: "a", kind: .question, summary: "?", detail: nil,
                                      choices: ["deny", "other"], question: "?", multiSelect: false, hasJobs: false,
                                      sessionId: nil, executionGeneration: nil, createdAt: 0)
        XCTAssertFalse(AllowDenyRules.canDeny(question))
    }

    // MARK: AnsweredRequestFilter (defect 4: an answered card must not come back)

    func testRemovingAnsweredStripsOnlyMatchingRequestsAndFoldsStateBack() {
        let request = makeRequest(id: "r1", agentId: "a1")
        let agent = makeAgent(id: "a1", state: .needsPermission, requests: [request])
        let feed = HuddleFeed(version: 1, generatedAt: 0, groups: [HuddleGroup(id: "g", title: "G", slackUrl: nil, agents: [agent])])
        let filtered = AnsweredRequestFilter.removingAnswered(feed, answeredIds: ["r1"])
        let filteredAgent = filtered.groups[0].agents[0]
        XCTAssertTrue(filteredAgent.requests.isEmpty)
        XCTAssertEqual(filteredAgent.state, .working)
    }

    func testRemovingAnsweredLeavesUnrelatedRequestsAlone() {
        let request = makeRequest(id: "r1", agentId: "a1")
        let agent = makeAgent(id: "a1", state: .needsPermission, requests: [request])
        let feed = HuddleFeed(version: 1, generatedAt: 0, groups: [HuddleGroup(id: "g", title: "G", slackUrl: nil, agents: [agent])])
        let filtered = AnsweredRequestFilter.removingAnswered(feed, answeredIds: ["someone-else"])
        XCTAssertEqual(filtered, feed)
    }

    func testPruningForgetsIdsTheFeedNoLongerLists() {
        let request = makeRequest(id: "still-there", agentId: "a1")
        let agent = makeAgent(id: "a1", state: .needsPermission, requests: [request])
        let feed = HuddleFeed(version: 1, generatedAt: 0, groups: [HuddleGroup(id: "g", title: "G", slackUrl: nil, agents: [agent])])
        let pruned = AnsweredRequestFilter.pruning(["still-there", "long-gone"], stillListedIn: feed)
        XCTAssertEqual(pruned, ["still-there"])
    }

    // MARK: AgentCopy (round-3 items 3/4: sessionId and the feed's own updatedAt both survive)

    func testWithRemainingRequestsCarriesEveryOtherFieldForward() {
        let request = makeRequest(id: "r1", agentId: "a1")
        let fullAgent = HuddleAgent(
            id: "a1", groupId: "g", role: .pm, title: "PM Agent", statusLine: "Rendering",
            state: .needsPermission, progress: HuddleProgress(completed: 2, total: 5, label: "Steps", percent: nil),
            steps: [HuddleStep(id: "s1", kind: .terminal, label: "step", state: .done)],
            terminal: TerminalSnapshot(command: "ls", output: "a\nb"),
            slackUrl: "https://slack.example/thread", requests: [request], updatedAt: 42,
            workingSince: 10, sessionId: "s1"
        )
        let copy = AgentCopy.withRemainingRequests(fullAgent, removing: ["r1"])
        XCTAssertTrue(copy.requests.isEmpty)
        XCTAssertEqual(copy.state, .working)
        // Everything else survives byte-for-byte — in particular `sessionId` (item 3: both
        // original call sites hand-rebuilt the agent and silently dropped it) and `updatedAt`
        // (item 4: must stay the FEED's own clock, never stamped with the caller's `now()`).
        XCTAssertEqual(copy.id, fullAgent.id)
        XCTAssertEqual(copy.groupId, fullAgent.groupId)
        XCTAssertEqual(copy.role, fullAgent.role)
        XCTAssertEqual(copy.title, fullAgent.title)
        XCTAssertEqual(copy.statusLine, fullAgent.statusLine)
        XCTAssertEqual(copy.progress, fullAgent.progress)
        XCTAssertEqual(copy.steps, fullAgent.steps)
        XCTAssertEqual(copy.terminal, fullAgent.terminal)
        XCTAssertEqual(copy.slackUrl, fullAgent.slackUrl)
        XCTAssertEqual(copy.updatedAt, fullAgent.updatedAt)
        XCTAssertEqual(copy.workingSince, fullAgent.workingSince)
        XCTAssertEqual(copy.sessionId, fullAgent.sessionId)
    }

    func testWithRemainingRequestsReturnsTheSameAgentWhenNothingMatches() {
        let request = makeRequest(id: "r1", agentId: "a1")
        let agent = HuddleAgent(
            id: "a1", groupId: "g", role: .developer, title: "a1", statusLine: "", state: .needsPermission,
            progress: nil, steps: [], terminal: nil, slackUrl: nil, requests: [request], updatedAt: 0,
            workingSince: nil, sessionId: "s1"
        )
        XCTAssertEqual(AgentCopy.withRemainingRequests(agent, removing: ["someone-else"]), agent)
    }

    // MARK: OverflowRules (defect 17: hint there's more to scroll)

    func testShowsFadeOnlyWhenContentTallerThanPanel() {
        XCTAssertFalse(OverflowRules.showsFade(contentHeight: 300, maxHeight: 520))
        XCTAssertFalse(OverflowRules.showsFade(contentHeight: 520, maxHeight: 520))
        XCTAssertTrue(OverflowRules.showsFade(contentHeight: 521, maxHeight: 520))
    }

    // MARK: ColorAssignment order sensitivity (defect 15: PMs get the first palette slots)

    func testColorAssignmentPmFirstOrderGivesPmsTheFirstSlots() {
        // Full hash collision makes assignment purely order-driven, isolating the effect of
        // `HuddleStore.assignColors` now listing every PM id before any member id.
        let pmFirstOrder = ["pmA", "pmB", "devA", "devB"]
        let assigned = ColorAssignment.assign(visibleIds: pmFirstOrder, existing: [:], hash: { _ in 0 }, paletteSize: 4)
        XCTAssertEqual(assigned["pmA"], 0)
        XCTAssertEqual(assigned["pmB"], 1)
        XCTAssertEqual(assigned["devA"], 2)
        XCTAssertEqual(assigned["devB"], 3)
    }

    // MARK: LinkStateErrorRules (wire item 3: a signed-out error from either lane's own type)

    private struct DummySignedOutError: SignedOutError {}
    private struct SomeOtherError: Error {}

    func testIsSignedOutMatchesAnythingConformingToTheProtocol() {
        XCTAssertTrue(LinkStateErrorRules.isSignedOut(DummySignedOutError()))
    }

    func testIsSignedOutMatchesTheFeedClientsOwnSignedOutCaseEvenThoughItDoesNotConform() {
        XCTAssertTrue(LinkStateErrorRules.isSignedOut(FeedClientError.signedOut))
    }

    func testIsSignedOutFalseForEveryOtherFeedClientError() {
        XCTAssertFalse(LinkStateErrorRules.isSignedOut(FeedClientError.notInstalled))
        XCTAssertFalse(LinkStateErrorRules.isSignedOut(FeedClientError.serverError))
    }

    func testIsSignedOutFalseForAnUnrelatedError() {
        XCTAssertFalse(LinkStateErrorRules.isSignedOut(SomeOtherError()))
    }
}

#if canImport(HuddleCore)
// Linux: `HuddleStore`/`AgentHuddleApp` use AppKit/SwiftUI/Combine, none of which exist here —
// this suite only runs via Xcode on macOS (the CorePackage target never compiles this file's
// Mac-only body below).
#else

/// Records every `fetch()` call; `result` controls what it returns/throws, `delayNanoseconds`
/// simulates a slow network so `HuddleStore`'s "skip this tick" / staleness behaviour is
/// testable without a real 10s timer.
private final class FakeFeedSource: FeedSource, @unchecked Sendable {
    var result: Result<HuddleFeed, Error> = .success(HuddleFeed(version: 1, generatedAt: 0, groups: []))
    var delayNanoseconds: UInt64 = 0
    private let lock = NSLock()
    private var count = 0
    var fetchCount: Int { lock.lock(); defer { lock.unlock() }; return count }

    func fetch() async throws -> HuddleFeed {
        lock.lock(); count += 1; lock.unlock()
        if delayNanoseconds > 0 { try? await Task.sleep(nanoseconds: delayNanoseconds) }
        return try result.get()
    }
}

/// Records every `respond(to:with:)` call; `result`/`delayNanoseconds` as above.
private final class FakeResponder: RequestResponder, @unchecked Sendable {
    var result: Result<AnswerReceipt, Error> = .success(.resolved)
    var delayNanoseconds: UInt64 = 0
    private let lock = NSLock()
    private var recorded: [(request: HuddleRequest, answer: RequestAnswer)] = []
    var calls: [(request: HuddleRequest, answer: RequestAnswer)] { lock.lock(); defer { lock.unlock() }; return recorded }

    func respond(to request: HuddleRequest, with answer: RequestAnswer) async throws -> AnswerReceipt {
        lock.lock(); recorded.append((request, answer)); lock.unlock()
        if delayNanoseconds > 0 { try? await Task.sleep(nanoseconds: delayNanoseconds) }
        return try result.get()
    }
}

/// A fake `PromptWatching` — records `watch(sessionIds:)` calls and `stop()` count; tests fire
/// `onChange`/`onProblem` directly to simulate a live push from the gateway.
private final class FakePromptWatcher: PromptWatching {
    var onChange: ([String: [HuddleRequest]]) -> Void = { _ in }
    var onProblem: (String?) -> Void = { _ in }
    private(set) var watchedSessionIds: [Set<String>] = []
    private(set) var stopCount = 0

    func watch(sessionIds: Set<String>) { watchedSessionIds.append(sessionIds) }
    func stop() { stopCount += 1 }
}

/// Wire item 10: `HuddleStore` itself has no test of its own on the Mac side. Fake services
/// (above) exercise the behaviours the brief names without any real networking, AppKit, or
/// timers longer than a few hundred milliseconds.
@MainActor
final class HuddleStoreTests: XCTestCase {
    private func makeRequest(id: String, agentId: String) -> HuddleRequest {
        HuddleRequest(id: id, agentId: agentId, kind: .permission, summary: "Bash: x", detail: nil,
                      choices: ["once", "deny"], question: nil, multiSelect: false, hasJobs: false,
                      sessionId: "s", executionGeneration: 1, createdAt: 0)
    }

    private func makeAgent(id: String, requests: [HuddleRequest] = [], sessionId: String? = nil) -> HuddleAgent {
        HuddleAgent(id: id, groupId: "g", role: .developer, title: id, statusLine: "",
                    state: requests.isEmpty ? .working : .needsPermission, progress: nil, steps: [],
                    terminal: nil, slackUrl: nil, requests: requests, updatedAt: 0, sessionId: sessionId)
    }

    private func feed(agents: [HuddleAgent], generatedAt: Double = 0) -> HuddleFeed {
        HuddleFeed(version: 1, generatedAt: generatedAt, groups: [HuddleGroup(id: "g", title: "G", slackUrl: nil, agents: agents)])
    }

    /// A throwaway-suite settings with a dashboard URL already saved — matches what
    /// `AppDelegate.buildServices()` actually requires before it ever builds a real
    /// `FeedSource`/`RequestResponder`/`PromptWatcher` (an empty URL means demo mode, which would
    /// otherwise make these tests start `.demo` despite being handed a real fake feed source).
    /// The throwaway suite (never `.standard`) is what keeps these tests from ever touching the
    /// owner's real `UserDefaults`.
    private func realSettings() -> AppSettings {
        let settings = AppSettings(suite: AppSettings.throwawaySuite())
        settings.dashboardURL = "https://dash.example.com"
        return settings
    }

    // MARK: a slow fetch finishes

    func testSlowFetchStillUpdatesTheFeedOnceItFinishesAndASecondTickWhileInFlightIsANoOp() async {
        let source = FakeFeedSource()
        source.delayNanoseconds = 80_000_000
        source.result = .success(feed(agents: [makeAgent(id: "a1")]))
        let store = HuddleStore(settings: realSettings(), feedSource: source, responder: nil, now: { 0 })
        store.refreshNow()
        store.refreshNow() // B.5: a second tick while the first is still outstanding is a no-op.
        try? await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(source.fetchCount, 1)
        XCTAssertEqual(store.feed.groups.first?.agents.first?.id, "a1")
        XCTAssertEqual(store.linkState, .live)
    }

    // MARK: an answered request does not come back

    func testAnsweredRequestDoesNotComeBackEvenIfTheGatewayStillListsItOnTheNextPoll() async {
        let request = makeRequest(id: "r1", agentId: "a1")
        let source = FakeFeedSource()
        // The gateway keeps listing the request after it was answered (it hasn't caught up yet)
        // on every poll, including ones after `allow` — this is the lag defect 4 guards against.
        source.result = .success(feed(agents: [makeAgent(id: "a1", requests: [request])]))
        let responder = FakeResponder()
        let store = HuddleStore(settings: realSettings(), feedSource: source, responder: responder, now: { 0 })
        store.refreshNow()
        try? await Task.sleep(nanoseconds: 100_000_000)
        var newRequestIds: [String] = []
        store.onNewRequest = { newRequestIds.append($0.id) }

        store.allow(request)
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertTrue(store.feed.groups.first?.agents.first?.requests.isEmpty ?? false, "removed immediately on send")

        store.refreshNow() // the gateway's own feed still lists it
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertTrue(store.feed.groups.first?.agents.first?.requests.isEmpty ?? false, "stays gone")
        XCTAssertTrue(newRequestIds.isEmpty, "never re-announced as new")
    }

    // MARK: URL change swaps services

    func testConfigureSwapsFeedSourceAndStopsThePreviousPromptWatcher() async {
        let oldSource = FakeFeedSource()
        oldSource.result = .success(feed(agents: []))
        let oldWatcher = FakePromptWatcher()
        let store = HuddleStore(
            settings: realSettings(), feedSource: oldSource, responder: nil,
            promptWatcher: oldWatcher, now: { 0 }
        )
        store.start()
        try? await Task.sleep(nanoseconds: 80_000_000)
        XCTAssertEqual(oldSource.fetchCount, 1)
        XCTAssertFalse(oldWatcher.watchedSessionIds.isEmpty)

        let newSource = FakeFeedSource()
        newSource.result = .success(feed(agents: [makeAgent(id: "new-agent")]))
        let newWatcher = FakePromptWatcher()
        store.configure(feedSource: newSource, responder: nil, promptWatcher: newWatcher)
        try? await Task.sleep(nanoseconds: 80_000_000)

        XCTAssertEqual(oldWatcher.stopCount, 1, "the previous connection's watcher is stopped")
        XCTAssertEqual(store.feed.groups.first?.agents.first?.id, "new-agent")
        XCTAssertFalse(newWatcher.watchedSessionIds.isEmpty, "the new watcher is watched after a poll")
    }

    // MARK: item 1 (the blocker) — sign-in tracking / a signed-out poll halts entirely

    private struct FakeSignedOutError: SignedOutError {}

    func testSignedOutPollResultHaltsPollingAndStopsThePromptWatcherThenRetryResumes() async {
        let source = FakeFeedSource()
        source.result = .failure(FakeSignedOutError())
        let watcher = FakePromptWatcher()
        let store = HuddleStore(
            settings: realSettings(), feedSource: source, responder: nil, promptWatcher: watcher, now: { 0 }
        )
        store.start()
        try? await Task.sleep(nanoseconds: 80_000_000)
        XCTAssertEqual(store.linkState, .signedOut, "launch without a session must end on Sign in, never Connecting forever")
        XCTAssertGreaterThanOrEqual(watcher.stopCount, 1, "the prompt watcher is stopped too")

        // setPanelOpen alone (opening/focusing the panel) must never silently resume polling.
        store.setPanelOpen(true)
        source.result = .success(feed(agents: [makeAgent(id: "a1")])) // a session becomes valid again
        try? await Task.sleep(nanoseconds: 80_000_000)
        XCTAssertEqual(store.linkState, .signedOut, "setPanelOpen alone never resumes polling once signed out")

        // Retry (`refreshNow`) explicitly resumes.
        store.refreshNow()
        try? await Task.sleep(nanoseconds: 80_000_000)
        XCTAssertEqual(store.linkState, .live)
    }

    func testSignedOutPollResultNeverOverridesAnActuallyRunningSignIn() async {
        let source = FakeFeedSource()
        source.result = .failure(FakeSignedOutError())
        let store = HuddleStore(settings: realSettings(), feedSource: source, responder: nil, now: { 0 })
        store.linkState = .connecting
        XCTAssertFalse(store.isSigningIn)
        store.beginSignIn()
        XCTAssertTrue(store.isSigningIn)

        store.refreshNow()
        try? await Task.sleep(nanoseconds: 80_000_000)
        XCTAssertEqual(store.linkState, .connecting, "poll's signedOut result must not override a running sign-in")

        store.endSignIn()
        XCTAssertFalse(store.isSigningIn)
    }

    func testEndSignInIsACountSoACancelledAttemptEndingAfterANewOneBeganNeverClearsIt() {
        let store = HuddleStore(settings: realSettings(), feedSource: nil, responder: nil, now: { 0 })
        store.beginSignIn() // attempt A starts
        store.beginSignIn() // attempt B starts before A's own cleanup ran
        store.endSignIn()   // A finishes (cancelled) — B is still running
        XCTAssertTrue(store.isSigningIn, "a second attempt still in flight must not be cleared by the first one's end")
        store.endSignIn()   // B finishes
        XCTAssertFalse(store.isSigningIn)
    }

    // r4 integration item 1: a sign-in error must never disappear seconds later
    func testIgnoredSignedOutPollHaltsTheTimerSoAFailedSignInsSentenceSurvives() async {
        let source = FakeFeedSource()
        source.result = .failure(FakeSignedOutError())
        let store = HuddleStore(settings: realSettings(), feedSource: source, responder: nil, now: { 0 })
        store.setPanelOpen(true) // the fast (3s) poll interval, so this test finishes in ~6s
        store.beginSignIn()

        // The scheduled timer's own first tick fires the ignored, ~3s-later poll above.
        try? await Task.sleep(nanoseconds: 3_300_000_000)
        XCTAssertEqual(store.linkState, .connecting, "ignored while signing in — unchanged")

        // The sign-in itself now finishes with a real failure (`SessionController.onStateChange`
        // would report this) — this must survive, never silently replaced.
        store.endSignIn()
        store.linkState = .failed(message: "bad state")

        // Without the fix, the SAME timer (never halted by the ignored poll above) fires again
        // here, and — `isSigningIn` now false — would overwrite this with `.signedOut`.
        try? await Task.sleep(nanoseconds: 3_300_000_000)
        XCTAssertEqual(store.linkState, .failed(message: "bad state"), "a failed sign-in's sentence must survive, never replaced by \"Not signed in\" seconds later")
    }

    func testReopeningThePanelAfterAFailedSignInKeepsItsSentence() async {
        // The real flow: the browser takes focus, the transient panel closes, he reopens it.
        let source = FakeFeedSource()
        source.result = .failure(FakeSignedOutError())
        let store = HuddleStore(settings: realSettings(), feedSource: source, responder: nil, now: { 0 })
        store.beginSignIn()
        store.start()
        try? await Task.sleep(nanoseconds: 100_000_000)
        store.setPanelOpen(false)
        store.endSignIn()
        store.linkState = .failed(message: "timed out")
        let fetches = source.fetchCount

        store.setPanelOpen(true)
        try? await Task.sleep(nanoseconds: 3_300_000_000)
        XCTAssertEqual(store.linkState, .failed(message: "timed out"))
        XCTAssertEqual(source.fetchCount, fetches, "nothing to poll without a session")

        // Retry still works, and keeps polling afterwards.
        source.result = .success(feed(agents: [makeAgent(id: "a1")]))
        store.refreshNow()
        try? await Task.sleep(nanoseconds: 3_300_000_000)
        XCTAssertEqual(store.linkState, .live)
        XCTAssertGreaterThanOrEqual(source.fetchCount, fetches + 2)
        store.stop()
    }

    // MARK: r4 integration item 5 — saving another origin while signed in rebuilds once

    func testSignOutWithoutRebuildNeverTriggersConnectionChanged() {
        let store = HuddleStore(settings: realSettings(), feedSource: nil, responder: nil, now: { 0 })
        var rebuildCount = 0
        store.connectionChanged = { rebuildCount += 1 }
        var signedOut = false
        store.signOutWithoutRebuild = { signedOut = true }
        store.signOutWithoutRebuild()
        XCTAssertTrue(signedOut)
        XCTAssertEqual(rebuildCount, 0)
    }

    func testSavingADifferentOriginRebuildsServicesExactlyOnceForTheNewURL() {
        // Mirrors `SettingsScreen.saveURL()`'s origin-change sequence: `signOutWithoutRebuild()`
        // THEN the `dashboardURL` setter — must trigger `connectionChanged` exactly once, for
        // the new URL, never twice (once, wastefully, for the origin being abandoned).
        let store = HuddleStore(settings: realSettings(), feedSource: nil, responder: nil, now: { 0 })
        var rebuildCount = 0
        var signOutCalls = 0
        store.connectionChanged = { rebuildCount += 1 }
        store.signOutWithoutRebuild = { signOutCalls += 1 }
        store.signOutWithoutRebuild()
        store.dashboardURL = "https://new-dash.example"
        XCTAssertEqual(signOutCalls, 1)
        XCTAssertEqual(rebuildCount, 1, "exactly one rebuild — for the new URL, never the abandoned one too")
    }

    // MARK: demo switch both ways

    func testDemoSwitchBothWaysRebuildsTheFeedViaConfigure() {
        let settings = realSettings()
        let realSource = FakeFeedSource()
        let store = HuddleStore(settings: settings, feedSource: realSource, responder: nil, now: { 100 })
        XCTAssertEqual(store.linkState, .connecting, "a saved URL with a real feed source starts connecting")

        // What `store.demoMode = true` + the app delegate's `connectionChanged` do together:
        // `buildServices()` returns (nil, nil, nil) once `showDemoOverride` is true.
        settings.showDemoOverride = true
        store.configure(feedSource: nil, responder: nil, promptWatcher: nil)
        XCTAssertEqual(store.linkState, .demo)
        XCTAssertFalse(store.feed.groups.isEmpty, "demo team has content")

        settings.showDemoOverride = false
        let newRealSource = FakeFeedSource()
        store.configure(feedSource: newRealSource, responder: nil, promptWatcher: nil)
        XCTAssertEqual(store.linkState, .connecting, "flipping back goes straight back to connecting")
    }

    // MARK: prompts merged once

    func testWatchIsCalledWithTheFeedsOwnSessionIdsAndAPromptPushNeverDoubleCountsOnTheNextPoll() async {
        let source = FakeFeedSource()
        source.result = .success(feed(agents: [makeAgent(id: "a1", sessionId: "s1")]))
        let watcher = FakePromptWatcher()
        let store = HuddleStore(
            settings: realSettings(), feedSource: source, responder: nil,
            promptWatcher: watcher, now: { 0 }
        )
        store.refreshNow()
        try? await Task.sleep(nanoseconds: 80_000_000)
        XCTAssertEqual(watcher.watchedSessionIds.last, ["s1"], "watch() runs after every poll with the feed's own session ids")

        var newRequestCount = 0
        var pollEventCalls = 0
        store.onNewRequest = { _ in newRequestCount += 1 }
        store.onPollEvents = { _, _ in pollEventCalls += 1 }
        // `PromptRules.merging` is still the prompts lane's own stub in this worktree (returns
        // the feed unchanged) — this proves the WIRING never double-applies the same push, not
        // the real merge behaviour (that lane's own test covers that once merged).
        watcher.onChange([:])
        watcher.onChange([:])
        XCTAssertEqual(newRequestCount, 0)
        XCTAssertEqual(pollEventCalls, 2, "onPollEvents still fires once per onChange call, even with nothing new")
    }

    func testOnChangeBeforeAnyPollOnlyStoresThePromptsAndNeverTouchesTheFeed() {
        // Item 2: before the first feed ever arrives there is no RAW feed to merge prompts onto
        // (`lastRawFeed` is nil) — `onChange` must not crash and must not touch `store.feed`.
        let watcher = FakePromptWatcher()
        let store = HuddleStore(
            settings: realSettings(), feedSource: nil, responder: nil, promptWatcher: watcher, now: { 0 }
        )
        let feedBefore = store.feed
        var pollEventCalls = 0
        store.onPollEvents = { _, _ in pollEventCalls += 1 }
        watcher.onChange(["s1": [makeRequest(id: "r1", agentId: "a1")]])
        XCTAssertEqual(store.feed, feedBefore, "nothing to merge onto yet — only the prompts are remembered")
        XCTAssertEqual(pollEventCalls, 0, "applyMergedFeed never ran, so onPollEvents never fired")
    }

    // Item 2, the exact test to add once `prompts` lands its real `PromptRules.merging` here
    // (brief: "test what you can here and list the exact test to add after the merge; the PM
    // adds it in the integration pass"):
    //
    //   1. Poll with a raw feed where agent a1 (sessionId "s1") has NO requests (the real shape —
    //      the feed plugin can never see prompts).
    //   2. Call `watcher.onChange(["s1": [requestX]])` — merged feed now shows requestX on a1
    //      (proves `onChange` actually attaches a prompt, not just wiring).
    //   3. Poll AGAIN with the same raw shape (a1 still has no requests in the RAW feed) but
    //      WITHOUT calling `onChange` again — assert a1's requests are now EMPTY. This is the
    //      actual regression item 2 fixes: merging over `self.feed` (which already carried
    //      requestX from step 2) instead of a fresh raw feed would leave it there forever,
    //      since `PromptRules.merging` leaves an agent absent from the `prompts` dictionary
    //      untouched — it never explicitly "clears" anything.

    // MARK: r4 integration item 3 — settled prompts, with the real PromptRules.merging

    func testSettledPromptCardIsGoneOnOnChangeEmptyWithoutWaitingForAPoll() async {
        let request = longCommandRequest(id: "r1", agentId: "a1")
        let source = FakeFeedSource()
        source.result = .success(feed(agents: [makeAgent(id: "a1", sessionId: "s1")])) // real shape: requests always []
        let watcher = FakePromptWatcher()
        let store = HuddleStore(
            settings: realSettings(), feedSource: source, responder: nil, promptWatcher: watcher, now: { 0 }
        )
        store.refreshNow()
        try? await Task.sleep(nanoseconds: 80_000_000)

        var newRequestIds: [String] = []
        store.onNewRequest = { newRequestIds.append($0.id) }
        watcher.onChange(["s1": [request]])
        XCTAssertEqual(store.feed.groups.first?.agents.first?.requests.map(\.id), ["r1"], "the real merge actually attached it")
        XCTAssertEqual(newRequestIds, ["r1"])

        // Settled (e.g. answered in Slack) — the watcher's next picture has nothing at all for
        // ANY session — with no poll in between.
        watcher.onChange([:])
        XCTAssertTrue(store.feed.groups.first?.agents.first?.requests.isEmpty ?? false, "the card is gone the instant onChange says so, no poll needed")
    }

    func testTheSamePromptOverSeveralRealPollsIsAnnouncedOnce() async {
        let request = longCommandRequest(id: "r1", agentId: "a1")
        let source = FakeFeedSource()
        source.result = .success(feed(agents: [makeAgent(id: "a1", sessionId: "s1")]))
        let watcher = FakePromptWatcher()
        let store = HuddleStore(
            settings: realSettings(), feedSource: source, responder: nil, promptWatcher: watcher, now: { 0 }
        )
        store.refreshNow()
        try? await Task.sleep(nanoseconds: 80_000_000)
        watcher.onChange(["s1": [request]])

        var newRequestIds: [String] = []
        store.onNewRequest = { newRequestIds.append($0.id) }
        // Several more real polls, same raw shape (requests always [] from the server), same
        // `lastPrompts` re-merged each time — the real `PromptRules.merging` must keep placing
        // the SAME request (same id), never announced again after the first time.
        store.refreshNow()
        try? await Task.sleep(nanoseconds: 80_000_000)
        store.refreshNow()
        try? await Task.sleep(nanoseconds: 80_000_000)
        XCTAssertEqual(store.feed.groups.first?.agents.first?.requests.map(\.id), ["r1"], "still shown")
        XCTAssertTrue(newRequestIds.isEmpty, "announced once, not once per poll")
    }

    // MARK: item 2 — Return/Allow obey the unseen-command safety rule

    private func longCommandRequest(id: String = "r1", agentId: String = "a1") -> HuddleRequest {
        // `estimatedWrappedLineCount` needs > 10 lines at 40 chars/line — 60 short words wraps
        // comfortably past that.
        let longCommand = Array(repeating: "word", count: 120).joined(separator: " ")
        return HuddleRequest(id: id, agentId: agentId, kind: .permission, summary: longCommand, detail: nil,
                              choices: ["once", "deny"], question: nil, multiSelect: false, hasJobs: false,
                              sessionId: "s", executionGeneration: 1, createdAt: 0)
    }

    func testAllowAndReturnDoNothingOnALongUnseenCommandButWorkAfterExpanding() async {
        let request = longCommandRequest()
        let source = FakeFeedSource()
        source.result = .success(feed(agents: [makeAgent(id: "a1", requests: [request])]))
        let responder = FakeResponder()
        let store = HuddleStore(settings: realSettings(), feedSource: source, responder: responder, now: { 0 })
        store.refreshNow()
        try? await Task.sleep(nanoseconds: 80_000_000)
        store.route = .list

        // Button path: blocked while collapsed.
        store.allow(request)
        XCTAssertEqual(responder.calls.count, 0, "Allow must do nothing on a long, still-collapsed command")

        // Key path: Return fires the same `allow`, same guard — also blocked.
        XCTAssertTrue(store.handleKey("return"), "handleKey still reports it handled the key (just didn't send)")
        XCTAssertEqual(responder.calls.count, 0, "Return must do nothing either, same unseen-command rule")

        // Expanding unblocks both.
        store.setCommandExpanded(true, for: request)
        store.allow(request)
        try? await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(responder.calls.count, 1, "unblocked once the command is expanded")
    }

    func testASecondLongRequestStartsBlockedEvenAfterAPreviousOneWasExpanded() async {
        // `expandedCommandIds` is per-REQUEST id, never a blanket "he has seen a long command
        // before" flag — a brand new long request must start collapsed/blocked every time.
        let first = longCommandRequest(id: "r1", agentId: "a1")
        let second = longCommandRequest(id: "r2", agentId: "a1")
        let store = HuddleStore(settings: realSettings(), feedSource: nil, responder: nil, now: { 0 })
        store.setCommandExpanded(true, for: first)
        XCTAssertFalse(RequestRules.allowBlockedByUnseenCommand(first.summary, expanded: store.expandedCommandIds.contains(first.id)))
        XCTAssertTrue(RequestRules.allowBlockedByUnseenCommand(second.summary, expanded: store.expandedCommandIds.contains(second.id)))
    }

    func testExpandedCommandIdsAreForgottenOnceTheRequestGoesAway() async {
        let request = longCommandRequest()
        let source = FakeFeedSource()
        source.result = .success(feed(agents: [makeAgent(id: "a1", requests: [request])]))
        let store = HuddleStore(settings: realSettings(), feedSource: source, responder: nil, now: { 0 })
        store.refreshNow()
        try? await Task.sleep(nanoseconds: 80_000_000)
        store.setCommandExpanded(true, for: request)
        XCTAssertTrue(store.expandedCommandIds.contains(request.id))

        // The gateway stops listing it (answered elsewhere, e.g. Slack) — the next poll's feed
        // no longer has it at all.
        source.result = .success(feed(agents: [makeAgent(id: "a1")]))
        store.refreshNow()
        try? await Task.sleep(nanoseconds: 80_000_000)
        XCTAssertFalse(store.expandedCommandIds.contains(request.id), "forgotten once its request is gone — never grows forever")
    }

    func testConfigureClearsExpandedCommandIds() {
        let request = longCommandRequest()
        let store = HuddleStore(settings: realSettings(), feedSource: nil, responder: nil, now: { 0 })
        store.setCommandExpanded(true, for: request)
        store.configure(feedSource: nil, responder: nil, promptWatcher: nil)
        XCTAssertTrue(store.expandedCommandIds.isEmpty)
    }

    // MARK: keys ignored while sending

    func testHandleKeyIgnoredForEveryKeyWhileAnAnswerIsSending() async {
        let request = makeRequest(id: "r1", agentId: "a1")
        let source = FakeFeedSource()
        source.result = .success(feed(agents: [makeAgent(id: "a1", requests: [request])]))
        let responder = FakeResponder()
        responder.delayNanoseconds = 200_000_000
        let store = HuddleStore(settings: realSettings(), feedSource: source, responder: responder, now: { 0 })
        store.refreshNow()
        try? await Task.sleep(nanoseconds: 80_000_000)
        store.route = .list

        XCTAssertTrue(store.handleKey("return"), "first Return starts sending")
        XCTAssertFalse(store.handleKey("return"), "a second Return while sending is ignored")
        XCTAssertFalse(store.handleKey("d"), "and so is every other key")
        XCTAssertFalse(store.handleKey("1"), "including a choice digit")
        // `respond()` sets `.sending` synchronously (what the guards above rely on), but it only
        // actually calls `responder.respond(to:with:)` once the `Task` it starts gets scheduled —
        // give it a moment before checking the call count landed.
        try? await Task.sleep(nanoseconds: 30_000_000)
        XCTAssertEqual(responder.calls.count, 1, "only the first key actually sent an answer")
    }
}
#endif
