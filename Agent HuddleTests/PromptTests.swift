import XCTest
#if canImport(HuddleCore)
@testable import HuddleCore
#else
@testable import Agent_Huddle
#endif

/// Lane `prompts`: `PromptRules` on both platforms, `PromptWatcher` on the Mac.
final class PromptTests: XCTestCase {
    private func agent(
        id: String = "a1", sessionId: String? = "s1", state: AgentState = .working, requests: [HuddleRequest] = []
    ) -> HuddleAgent {
        HuddleAgent(
            id: id, groupId: "g1", role: .developer, title: "Dev", statusLine: "Working",
            state: state, progress: nil, steps: [], terminal: nil, slackUrl: nil, requests: requests,
            updatedAt: 100, sessionId: sessionId
        )
    }

    private func feed(_ agents: [HuddleAgent]) -> HuddleFeed {
        HuddleFeed(version: 1, generatedAt: 100, groups: [HuddleGroup(id: "g1", title: "Project", slackUrl: nil, agents: agents)])
    }

    private func permissionRequest(
        id: String = "p1", agentId: String = "", sessionId: String? = "s1", createdAt: Double = 1, hasJobs: Bool = false
    ) -> HuddleRequest {
        HuddleRequest(id: id, agentId: agentId, kind: .permission, summary: "Bash: ls", detail: nil,
                      choices: ["once", "deny"], question: nil, multiSelect: false, hasJobs: hasJobs,
                      sessionId: sessionId, executionGeneration: 2, createdAt: createdAt)
    }

    private func questionRequest(
        id: String = "q1", agentId: String = "", sessionId: String? = "s1", createdAt: Double = 1
    ) -> HuddleRequest {
        HuddleRequest(id: id, agentId: agentId, kind: .question, summary: "Pick", detail: nil,
                      choices: ["A", "B"], question: "Pick", multiSelect: false, hasJobs: false,
                      sessionId: sessionId, executionGeneration: 2, createdAt: createdAt)
    }

    // MARK: - sessionIds(in:)

    func testSessionIdsCollectsEveryAgentsSessionIdWithoutDuplicates() {
        let f = feed([agent(id: "a1", sessionId: "s1"), agent(id: "a2", sessionId: "s1"), agent(id: "a3", sessionId: nil)])
        XCTAssertEqual(PromptRules.sessionIds(in: f), ["s1"])
    }

    // MARK: - merging(_:prompts:)

    func testMergingPlacesRequestsOnlyOnTheAgentWithThatSessionId() {
        let f = feed([agent(id: "a1", sessionId: "s1"), agent(id: "a2", sessionId: "s2")])
        let merged = PromptRules.merging(f, prompts: ["s1": [permissionRequest()]])
        let a1 = merged.groups[0].agents[0]
        let a2 = merged.groups[0].agents[1]
        XCTAssertEqual(a1.requests.map(\.id), ["p1"])
        XCTAssertEqual(a1.state, .needsPermission)
        XCTAssertTrue(a2.requests.isEmpty)
        XCTAssertEqual(a2.state, .working, "an agent without prompts stays as it was")
    }

    func testMergingStampsTheOwningAgentsIdOntoEachRequest() {
        let f = feed([agent(id: "dev-1", sessionId: "s1")])
        let merged = PromptRules.merging(f, prompts: ["s1": [permissionRequest(agentId: "")]])
        XCTAssertEqual(merged.groups[0].agents[0].requests[0].agentId, "dev-1")
    }

    func testMergingSortsOldestFirstAndQuestionBeatsPermissionForState() {
        let f = feed([agent(sessionId: "s1")])
        // A later permission and an earlier question for the same session: state follows the
        // OLDEST request, same convention as `AnsweredRequestFilter`/`DemoTeam`.
        let merged = PromptRules.merging(f, prompts: [
            "s1": [permissionRequest(id: "p1", createdAt: 5), questionRequest(id: "q1", createdAt: 1)],
        ])
        let requests = merged.groups[0].agents[0].requests
        XCTAssertEqual(requests.map(\.id), ["q1", "p1"], "oldest first")
        XCTAssertEqual(merged.groups[0].agents[0].state, .asksQuestion)
    }

    func testMergingWithNoPromptsAtAllReturnsTheFeedUnchanged() {
        let f = feed([agent(sessionId: "s1")])
        XCTAssertEqual(PromptRules.merging(f, prompts: [:]), f)
    }

    func testMergingIgnoresAnEmptyPromptListForASession() {
        let f = feed([agent(sessionId: "s1", state: .done)])
        let merged = PromptRules.merging(f, prompts: ["s1": []])
        XCTAssertEqual(merged, f, "an empty list is still \"no prompts\": the agent stays as it was")
    }

    func testMergingNeverDuplicatesOnASecondCall() {
        let f = feed([agent(sessionId: "s1")])
        let once = PromptRules.merging(f, prompts: ["s1": [permissionRequest()]])
        let twice = PromptRules.merging(once, prompts: ["s1": [permissionRequest()]])
        XCTAssertEqual(twice.groups[0].agents[0].requests.count, 1)
    }

    // MARK: - request(from:sessionId:receivedAt:)

    func testApprovalPromptMapsCommandToSummaryAndDescriptionWhyRunsOnToDetail() throws {
        let payload: [String: Any] = [
            "kind": "approval", "prompt_id": "p1", "execution_generation": 3,
            "command": "rm -rf /tmp/x", "description": "Deletes a temp dir",
            "why": "cleanup", "runs_on": "vps-1", "choices": ["once", "deny"],
        ]
        let request = try XCTUnwrap(PromptRules.request(from: payload, sessionId: "s1", receivedAt: 42))
        XCTAssertEqual(request.kind, .permission)
        XCTAssertEqual(request.summary, "rm -rf /tmp/x")
        XCTAssertEqual(request.detail, "Deletes a temp dir\nWhy: cleanup\nRuns on: vps-1")
        XCTAssertEqual(request.executionGeneration, 3)
        XCTAssertEqual(request.sessionId, "s1", "tagged with the ASKED session id, never a compressed reply's own")
        XCTAssertEqual(request.choices, ["once", "deny"])
        XCTAssertFalse(request.hasJobs)
    }

    func testApprovalPromptWithNoDescriptionWhyOrRunsOnHasNilDetail() throws {
        let payload: [String: Any] = ["kind": "approval", "prompt_id": "p1", "command": "ls", "choices": ["once", "deny"]]
        let request = try XCTUnwrap(PromptRules.request(from: payload, sessionId: "s1", receivedAt: 42))
        XCTAssertNil(request.detail)
    }

    func testApprovalPromptWithJobsSetsHasJobs() throws {
        let payload: [String: Any] = [
            "kind": "approval", "prompt_id": "p1", "command": "schedule x",
            "choices": ["once", "deny"], "jobs": [["index": 1, "name": "a", "summary": "b"]],
        ]
        let request = try XCTUnwrap(PromptRules.request(from: payload, sessionId: "s1", receivedAt: 42))
        XCTAssertTrue(request.hasJobs)
    }

    func testApprovalPromptWithEditIsTreatedLikeHasJobsSoOnlyDenyAndInSlackAreOffered() throws {
        let payload: [String: Any] = [
            "kind": "approval", "prompt_id": "p1", "command": "edit the schedule",
            "choices": ["once", "deny"], "edit": ["field": "value"],
        ]
        let request = try XCTUnwrap(PromptRules.request(from: payload, sessionId: "s1", receivedAt: 42))
        XCTAssertTrue(request.hasJobs, "an edit prompt can't be judged from one command line, same as a jobs card")
        XCTAssertFalse(AllowDenyRules.canAllow(request), "Allow is never offered for it, same seam as a jobs card")
        XCTAssertTrue(AllowDenyRules.canDeny(request))
    }

    func testClarifyPromptMapsQuestionAndMultiSelect() throws {
        let payload: [String: Any] = [
            "kind": "clarify", "prompt_id": "q1", "execution_generation": 5,
            "question": "Which env?", "choices": ["staging", "prod"], "multi_select": true,
        ]
        let request = try XCTUnwrap(PromptRules.request(from: payload, sessionId: "s1", receivedAt: 42))
        XCTAssertEqual(request.kind, .question)
        XCTAssertEqual(request.summary, "Which env?")
        XCTAssertEqual(request.question, "Which env?")
        XCTAssertTrue(request.multiSelect)
        XCTAssertEqual(request.choices, ["staging", "prod"])
    }

    func testUnknownKindMapsToUnknownNeverQuestionOrPermission() throws {
        let payload: [String: Any] = ["kind": "some_future_kind", "prompt_id": "x1", "command": "mystery"]
        let request = try XCTUnwrap(PromptRules.request(from: payload, sessionId: "s1", receivedAt: 42))
        XCTAssertEqual(request.kind, .unknown)
    }

    func testMissingKindAlsoMapsToUnknown() throws {
        let payload: [String: Any] = ["prompt_id": "x1"]
        let request = try XCTUnwrap(PromptRules.request(from: payload, sessionId: "s1", receivedAt: 42))
        XCTAssertEqual(request.kind, .unknown)
    }

    func testMissingPromptIdReturnsNilRatherThanAMalformedRequest() {
        XCTAssertNil(PromptRules.request(from: ["kind": "approval", "command": "ls"], sessionId: "s1", receivedAt: 42))
        XCTAssertNil(PromptRules.request(from: ["kind": "approval", "prompt_id": ""], sessionId: "s1", receivedAt: 42))
    }

    func testCreatedAtFallsBackToReceivedAtWhenTheWireOmitsIt() throws {
        // `_stamps` only stamps `created_at` for a prompt with a deadline.
        let noDeadline = try XCTUnwrap(PromptRules.request(from: ["kind": "clarify", "prompt_id": "q1", "question": "?"],
                                                            sessionId: "s1", receivedAt: 99))
        XCTAssertEqual(noDeadline.createdAt, 99)
        let withDeadline = try XCTUnwrap(PromptRules.request(
            from: ["kind": "clarify", "prompt_id": "q1", "question": "?", "created_at": 7],
            sessionId: "s1", receivedAt: 99))
        XCTAssertEqual(withDeadline.createdAt, 7, "the gateway's own stamp wins over the receive-time guess")
    }

    // MARK: - resumeOutcome(result:askedSessionId:receivedAt:)

    func testResumeOutcomeReadsLiveSessionIdSubscriptionIdAndPrompts() throws {
        let result: [String: Any] = [
            "session_id": "s1-resolved", "subscription_id": "sub-9",
            "prompts": [["kind": "approval", "prompt_id": "p1", "command": "ls", "choices": ["once", "deny"]]],
        ]
        let outcome = try XCTUnwrap(PromptRules.resumeOutcome(result: result, askedSessionId: "s1", receivedAt: 1))
        XCTAssertEqual(outcome.liveSessionId, "s1-resolved")
        XCTAssertEqual(outcome.subscriptionId, "sub-9")
        XCTAssertEqual(outcome.prompts.count, 1)
        XCTAssertEqual(outcome.prompts[0].sessionId, "s1", "tagged with the ASKED id, not the resolved one")
    }

    func testResumeOutcomeWithNoPromptsIsAnEmptyArrayNotNil() throws {
        let outcome = try XCTUnwrap(PromptRules.resumeOutcome(
            result: ["session_id": "s1", "subscription_id": "sub-1"], askedSessionId: "s1", receivedAt: 1))
        XCTAssertEqual(outcome.prompts, [])
    }

    func testResumeOutcomeIsNilWithoutBothIds() {
        XCTAssertNil(PromptRules.resumeOutcome(result: ["subscription_id": "sub-1"], askedSessionId: "s1", receivedAt: 1))
        XCTAssertNil(PromptRules.resumeOutcome(result: ["session_id": "s1"], askedSessionId: "s1", receivedAt: 1))
    }

    // MARK: - deadline(from:) / resumeOutcome's deadlines (brief round 3 item 12)

    func testDeadlineReadsDeadlineAtWhenPresent() {
        XCTAssertEqual(PromptRules.deadline(from: ["deadline_at": 123.5]), 123.5)
        XCTAssertEqual(PromptRules.deadline(from: ["deadline_at": 123]), 123, "an Int literal bridges too")
        XCTAssertNil(PromptRules.deadline(from: [:]), "no timeout on this prompt: never invented")
    }

    func testResumeOutcomeCollectsDeadlinesOnlyForPromptsThatCarryOne() throws {
        let result: [String: Any] = [
            "session_id": "s1", "subscription_id": "sub-1",
            "prompts": [
                ["kind": "approval", "prompt_id": "p1", "command": "ls", "choices": ["once", "deny"]],
                ["kind": "clarify", "prompt_id": "q1", "question": "?", "deadline_at": 999.0],
            ],
        ]
        let outcome = try XCTUnwrap(PromptRules.resumeOutcome(result: result, askedSessionId: "s1", receivedAt: 1))
        XCTAssertEqual(outcome.deadlines, ["q1": 999.0])
    }
}

#if canImport(HuddleCore)
// Linux: `PromptWatcher` is an App-layer type (`URLSessionWebSocketTask`), not part of the
// Linux-compiled `HuddleCore` package (like `AnswerSocketTests`); this suite only runs via Xcode
// on macOS.
#else
import Foundation

/// A scripted fake `PromptConnection`: `send` inspects `session.resume`/`session.detach` frames
/// and queues a reply under the SAME frame id (`PromptWatcher`'s rpc-id counter is shared across
/// concurrent attaches, so a fixed id would not survive the two-sessions tests); `pushEvent`
/// injects an `approval.request`/`clarify.request`/`*.settled`/`session.replay_gap` frame as if
/// the gateway sent it unprompted (queued BEFORE `watch` is even called, a test can reproduce
/// "arrived before the resume reply" deterministically — no scheduling luck, round-3's own
/// complaint about the old suite); `pushUndecodableFrame` queues one frame `receive()` cannot
/// decode (round-3 item 9); `simulateServerDrop` makes a subsequent `receive()` fail, as a real
/// dropped socket would, distinct from `close()` (what `PromptWatcher` itself calls).
final class FakePromptConnection: PromptConnection, @unchecked Sendable {
    enum ResumeBehavior {
        /// `liveSessionId` nil means "same as asked" (the common, uncompressed case).
        case ok(liveSessionId: String? = nil, subscriptionId: String = "sub-1", prompts: [[String: Any]] = [])
        case refused(reason: String = "invalid_params")
        /// Never replies: `session.resume` was sent but nothing answers it — the resume timeout.
        case never
    }

    enum PingBehavior {
        case succeeds
        case fails
        /// Never completes (round-3 item 8's dead-socket case) — `PromptWatcher`'s own
        /// `pingWithTimeout` is what ends it, by cancelling (and closing) past its timeout.
        case hangs
    }

    private enum QueuedItem {
        case frame([String: Any])
        case decodeFailure
    }

    private let lock = NSLock()
    private var resumeBehaviors: [String: ResumeBehavior]
    private var pingBehavior: PingBehavior
    private var pendingItems: [QueuedItem] = []
    private(set) var sentFrames: [[String: Any]] = []
    private var dropped = false
    private(set) var closeCount = 0

    init(resumeBehaviors: [String: ResumeBehavior] = [:], pingBehavior: PingBehavior = .succeeds) {
        self.resumeBehaviors = resumeBehaviors
        self.pingBehavior = pingBehavior
    }

    /// Test-only: lets a test change what the NEXT `session.resume` for `sessionId` gets, e.g.
    /// after first refusing it (round-3 item 3's retry, item 10's replay-gap re-attach).
    func setResumeBehavior(_ behavior: ResumeBehavior, for sessionId: String) {
        lock.lock(); resumeBehaviors[sessionId] = behavior; lock.unlock()
    }

    func send(_ frame: [String: Any]) async throws {
        lock.lock()
        defer { lock.unlock() }
        sentFrames.append(frame)
        guard frame["method"] as? String == "session.resume", let id = frame["id"] as? Int,
              let params = frame["params"] as? [String: Any], let sessionId = params["session_id"] as? String,
              let behavior = resumeBehaviors[sessionId] else { return }
        switch behavior {
        case .ok(let liveSessionId, let subscriptionId, let prompts):
            pendingItems.append(.frame([
                "jsonrpc": "2.0", "id": id,
                "result": ["session_id": liveSessionId ?? sessionId, "subscription_id": subscriptionId, "prompts": prompts],
            ]))
        case .refused(let reason):
            pendingItems.append(.frame(["jsonrpc": "2.0", "id": id, "error": ["code": -1, "message": reason]]))
        case .never:
            break
        }
    }

    func receive() async throws -> [String: Any] {
        while true {
            lock.lock()
            if !pendingItems.isEmpty {
                let item = pendingItems.removeFirst()
                lock.unlock()
                switch item {
                case .frame(let frame): return frame
                case .decodeFailure: throw PromptFrameDecodeFailed()
                }
            }
            if dropped {
                lock.unlock()
                throw URLError(.networkConnectionLost)
            }
            lock.unlock()
            try await Task.sleep(nanoseconds: 2_000_000)
        }
    }

    func ping() async throws {
        switch pingBehavior {
        case .succeeds: return
        case .fails: throw URLError(.networkConnectionLost)
        case .hangs: try await Task.sleep(nanoseconds: UInt64.max)
        }
    }

    func close() async {
        lock.lock(); dropped = true; closeCount += 1; lock.unlock()
    }

    /// Test-only: queues an unprompted event frame, as the gateway's fanout would deliver one.
    func pushEvent(_ frame: [String: Any]) {
        lock.lock(); pendingItems.append(.frame(frame)); lock.unlock()
    }

    /// Round-3 item 9: one frame `receive()` cannot decode — the read loop must skip it, not die.
    func pushUndecodableFrame() {
        lock.lock(); pendingItems.append(.decodeFailure); lock.unlock()
    }

    /// Test-only: makes the NEXT `receive()` fail, as a dropped socket would — distinct from
    /// `close()`, which is what `PromptWatcher` itself calls when it gives the connection up.
    func simulateServerDrop() {
        lock.lock(); dropped = true; lock.unlock()
    }

    func sentMethods() -> [String] {
        lock.lock(); defer { lock.unlock() }
        return sentFrames.compactMap { $0["method"] as? String }
    }
}

/// Hands out `connections` in order, one per `connect(to:)` — `PromptWatcher` reconnects by
/// opening a brand new connection, never reusing a dropped one.
final class FakePromptTransport: PromptTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var connections: [FakePromptConnection]
    private(set) var connectCount = 0
    /// Round-3 item 13: lets a test assert the actual URL, e.g. that a `+` in the token came out
    /// percent-encoded.
    private(set) var connectedURLs: [URL] = []
    /// Round-3 item 5: when armed, `connect(to:)` blocks until `releaseGate()` — models a slow
    /// handshake so a test can prove `watch` never opens a SECOND socket while one is pending.
    private var gateArmed = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init(connections: [FakePromptConnection]) {
        self.connections = connections
    }

    func armGate() {
        lock.lock(); gateArmed = true; lock.unlock()
    }

    func releaseGate() {
        lock.lock()
        gateArmed = false
        let pending = waiters
        waiters.removeAll()
        lock.unlock()
        for continuation in pending { continuation.resume() }
    }

    func connect(to url: URL) async throws -> PromptConnection {
        lock.lock()
        connectCount += 1
        connectedURLs.append(url)
        let shouldWait = gateArmed
        lock.unlock()
        if shouldWait {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                self.lock.lock()
                self.waiters.append(continuation)
                self.lock.unlock()
            }
        }
        lock.lock()
        defer { lock.unlock() }
        guard !connections.isEmpty else { throw URLError(.cannotConnectToHost) }
        return connections.removeFirst()
    }
}

/// A controllable "now" for `PromptWatcher`'s injectable `clock:` (round-3 item 3's per-id
/// backoff, tested without a real sleep). `@unchecked Sendable`: its own lock is the only access
/// path, same pattern as the fakes above.
final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Double

    init(_ start: Double = 1_700_000_000) {
        current = start
    }

    var now: Double {
        lock.lock(); defer { lock.unlock() }
        return current
    }

    func advance(by seconds: Double) {
        lock.lock(); current += seconds; lock.unlock()
    }

    func provider() -> @Sendable () -> Double {
        { [self] in self.now }
    }
}

private func eventFrame(type: String, sessionId: String, payload: [String: Any] = [:]) -> [String: Any] {
    ["jsonrpc": "2.0", "method": "event", "params": ["type": type, "session_id": sessionId, "payload": payload]]
}

private func approvalPayload(id: String, command: String = "ls", deadlineAt: Double? = nil) -> [String: Any] {
    var payload: [String: Any] = ["kind": "approval", "prompt_id": id, "command": command, "choices": ["once", "deny"]]
    if let deadlineAt { payload["deadline_at"] = deadlineAt }
    return payload
}

private struct WaitTimedOut: Error {}

/// `PromptWatcher`'s real socket behaviour against a scripted fake transport (round-3 review,
/// `r3-prompts.md`): every item gets a test that controls frame ORDER deterministically (via the
/// fake's own FIFO queue, pre-loaded before `watch` runs where the item needs "arrived before X")
/// rather than relying on real scheduling — the round-3 brief's own complaint about the prior
/// suite's `testPromptArrivingLaterIsReported`.
///
/// `@MainActor`: `PromptWatcher` itself is (its frozen contract), so every call into it — its
/// init, `watch(sessionIds:)`, `stop()`, `expireOverdue(now:)`, and the `onChange`/`onProblem`
/// closures this test sets — must run isolated to the same actor.
@MainActor
final class PromptWatcherTests: XCTestCase {
    private func watcher(
        _ transport: FakePromptTransport, minReconnectDelaySeconds: UInt64 = 0, maxReconnectDelaySeconds: UInt64 = 1,
        resumeTimeoutSeconds: UInt64 = 1, minUnattachedRetrySeconds: UInt64 = 30, maxUnattachedRetrySeconds: UInt64 = 300,
        pingIntervalSeconds: UInt64 = 3600, pingTimeoutSeconds: UInt64 = 10, expirySweepIntervalSeconds: UInt64 = 3600,
        clock: @escaping @Sendable () -> Double = { Date().timeIntervalSince1970 }
    ) -> PromptWatcher {
        PromptWatcher(
            baseURL: URL(string: "https://dash.example.com")!, tokenProvider: { "tok-secret" },
            transport: transport, minReconnectDelaySeconds: minReconnectDelaySeconds,
            maxReconnectDelaySeconds: maxReconnectDelaySeconds, resumeTimeoutSeconds: resumeTimeoutSeconds,
            minUnattachedRetrySeconds: minUnattachedRetrySeconds, maxUnattachedRetrySeconds: maxUnattachedRetrySeconds,
            pingIntervalSeconds: pingIntervalSeconds, pingTimeoutSeconds: pingTimeoutSeconds,
            expirySweepIntervalSeconds: expirySweepIntervalSeconds, clock: clock
        )
    }

    /// Polls until `predicate` passes or `timeout`, so a test never races the watcher's own
    /// background tasks. Fails loudly (never silently skips) on a real timeout.
    private func waitFor(
        timeout: TimeInterval = 2, file: StaticString = #filePath, line: UInt = #line, _ predicate: @escaping () -> Bool
    ) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while !predicate() {
            if Date() > deadline {
                XCTFail("condition never became true in time", file: file, line: line)
                throw WaitTimedOut()
            }
            try await Task.sleep(nanoseconds: 5_000_000)
        }
    }

    // MARK: - Item 1: a prompt can be missed for good

    func testPromptAlreadyOpenAtAttachIsReportedImmediately() async throws {
        let connection = FakePromptConnection(resumeBehaviors: ["s1": .ok(prompts: [approvalPayload(id: "p1")])])
        let subject = watcher(FakePromptTransport(connections: [connection]))
        var latest: [String: [HuddleRequest]] = [:]
        subject.onChange = { latest = $0 }
        subject.watch(sessionIds: ["s1"])
        try await waitFor { latest["s1"]?.map(\.id) == ["p1"] }
        subject.stop()
    }

    /// Round-3 item 1: an event published while the attach is still in flight (between the
    /// gateway joining this viewer and this socket actually getting the resume reply) must not be
    /// dropped. Queuing the event BEFORE `watch` is even called makes the fake's FIFO deliver it
    /// to the read loop first, deterministically — no scheduling luck.
    func testEventArrivingBeforeTheResumeReplyIsBufferedAndAppliedAfterTheSnapshot() async throws {
        let connection = FakePromptConnection(resumeBehaviors: ["s1": .ok()])
        connection.pushEvent(eventFrame(type: "approval.request", sessionId: "s1", payload: approvalPayload(id: "p2")))
        let subject = watcher(FakePromptTransport(connections: [connection]))
        var latest: [String: [HuddleRequest]] = [:]
        subject.onChange = { latest = $0 }
        subject.watch(sessionIds: ["s1"])
        try await waitFor { latest["s1"]?.map(\.id) == ["p2"] }
        subject.stop()
    }

    /// Round-3 item 1: "a settle must win over the snapshot" — a settle for a prompt the
    /// snapshot ALSO lists (settled in the narrow window the attach was in flight) must still end
    /// up removed, not resurrected by the snapshot that raced it.
    func testASettleBufferedDuringAttachWinsOverTheSnapshotThatAlsoListsIt() async throws {
        let connection = FakePromptConnection(resumeBehaviors: ["s1": .ok(prompts: [approvalPayload(id: "p1")])])
        connection.pushEvent(eventFrame(type: "approval.settled", sessionId: "s1", payload: ["prompt_id": "p1"]))
        let subject = watcher(FakePromptTransport(connections: [connection]))
        var latest: [String: [HuddleRequest]] = [:]
        subject.onChange = { latest = $0 }
        subject.watch(sessionIds: ["s1"])
        try await waitFor { latest["s1"] != nil }
        XCTAssertEqual(latest["s1"], [], "the buffered settle, replayed after the snapshot, must still win")
        subject.stop()
    }

    func testSettledElsewhereRemovesItFromThePicture() async throws {
        let connection = FakePromptConnection(resumeBehaviors: ["s1": .ok(prompts: [approvalPayload(id: "p1")])])
        let subject = watcher(FakePromptTransport(connections: [connection]))
        var latest: [String: [HuddleRequest]] = [:]
        subject.onChange = { latest = $0 }
        subject.watch(sessionIds: ["s1"])
        try await waitFor { latest["s1"]?.map(\.id) == ["p1"] }
        // "Settled elsewhere": answered from Slack, not from this app — just an unsolicited event.
        connection.pushEvent(eventFrame(type: "approval.settled", sessionId: "s1", payload: ["prompt_id": "p1"]))
        try await waitFor { latest["s1"]?.isEmpty == true }
        subject.stop()
    }

    func testTwoSessionsOneRefusedDoesNotStopTheOther() async throws {
        let connection = FakePromptConnection(resumeBehaviors: [
            "s1": .refused(), "s2": .ok(prompts: [approvalPayload(id: "p1")]),
        ])
        let subject = watcher(FakePromptTransport(connections: [connection]))
        var latest: [String: [HuddleRequest]] = [:]
        subject.onChange = { latest = $0 }
        subject.watch(sessionIds: ["s1", "s2"])
        try await waitFor { latest["s2"]?.map(\.id) == ["p1"] }
        XCTAssertNil(latest["s1"], "a refusal for s1 never surfaces as an error and never blocks s2")
        subject.stop()
    }

    // MARK: - Item 3: a failed attach is retried, never two in flight for one id

    func testFailedAttachIsRetriedOnALaterWatchCallWithGrowingBackoff() async throws {
        let clock = TestClock(1_000)
        let connection = FakePromptConnection(resumeBehaviors: ["s1": .refused()])
        let transport = FakePromptTransport(connections: [connection])
        let subject = watcher(transport, minUnattachedRetrySeconds: 10, maxUnattachedRetrySeconds: 40, clock: clock.provider())
        subject.watch(sessionIds: ["s1"])
        try await waitFor { connection.sentMethods().filter { $0 == "session.resume" }.count == 1 }
        subject.watch(sessionIds: ["s1"])  // immediately again: the 10s backoff has not elapsed
        try await Task.sleep(nanoseconds: 20_000_000)
        XCTAssertEqual(connection.sentMethods().filter { $0 == "session.resume" }.count, 1, "backoff not elapsed yet")
        clock.advance(by: 10)
        subject.watch(sessionIds: ["s1"])
        try await waitFor { connection.sentMethods().filter { $0 == "session.resume" }.count == 2 }
        subject.stop()
    }

    func testNeverTwoAttachesInFlightForTheSameId() async throws {
        let connection = FakePromptConnection(resumeBehaviors: ["s1": .never])
        let subject = watcher(FakePromptTransport(connections: [connection]), resumeTimeoutSeconds: 5)
        subject.watch(sessionIds: ["s1"])
        try await waitFor { connection.sentMethods().contains("session.resume") }
        subject.watch(sessionIds: ["s1"])
        subject.watch(sessionIds: ["s1"])
        try await Task.sleep(nanoseconds: 20_000_000)
        XCTAssertEqual(connection.sentMethods().filter { $0 == "session.resume" }.count, 1,
                       "never two attaches in flight for the same id")
        subject.stop()
    }

    // MARK: - Item 4: refusals are silent (D12)

    func testOnProblemCoversAStrandedSessionEvenWhileTheSocketIsUp() async throws {
        let connection = FakePromptConnection(resumeBehaviors: [
            "s1": .refused(), "s2": .ok(prompts: [approvalPayload(id: "p1")]),
        ])
        let subject = watcher(FakePromptTransport(connections: [connection]))
        var problems: [String?] = []
        subject.onProblem = { problems.append($0) }
        subject.watch(sessionIds: ["s1", "s2"])
        try await waitFor { problems.contains("Can't read requests for 1 agent. Answer those in Slack.") }
        subject.stop()
    }

    func testOnProblemClearsOnceTheStrandedSessionAttaches() async throws {
        let clock = TestClock(1_000)
        let connection = FakePromptConnection(resumeBehaviors: ["s1": .refused()])
        let subject = watcher(FakePromptTransport(connections: [connection]),
                              minUnattachedRetrySeconds: 10, maxUnattachedRetrySeconds: 40, clock: clock.provider())
        var problems: [String?] = []
        subject.onProblem = { problems.append($0) }
        subject.watch(sessionIds: ["s1"])
        try await waitFor { problems.contains("Can't read requests for 1 agent. Answer those in Slack.") }
        connection.setResumeBehavior(.ok(prompts: [approvalPayload(id: "p1")]), for: "s1")
        clock.advance(by: 10)
        subject.watch(sessionIds: ["s1"])
        try await waitFor { problems.last == .some(nil) }
        subject.stop()
    }

    // MARK: - Item 5: never two sockets

    func testWatchNeverOpensASecondSocketWhileOneIsConnecting() async throws {
        let connection = FakePromptConnection(resumeBehaviors: ["s1": .ok(prompts: [approvalPayload(id: "p1")])])
        let transport = FakePromptTransport(connections: [connection])
        transport.armGate()
        let subject = watcher(transport)
        subject.watch(sessionIds: ["s1"])
        try await Task.sleep(nanoseconds: 20_000_000)
        subject.watch(sessionIds: ["s1"])  // same ids, called again while still connecting
        try await Task.sleep(nanoseconds: 20_000_000)
        XCTAssertEqual(transport.connectCount, 1, "never a second socket while the first is still connecting")
        transport.releaseGate()
        var latest: [String: [HuddleRequest]] = [:]
        subject.onChange = { latest = $0 }
        try await waitFor { latest["s1"]?.map(\.id) == ["p1"] }
        XCTAssertEqual(transport.connectCount, 1)
        subject.stop()
    }
}
#endif
