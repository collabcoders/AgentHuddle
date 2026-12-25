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
        /// Round-4 item 2: the `send()` call for this session's resume THROWS outright (the frame
        /// never reaches the server) — distinct from `.refused` (a real reply came back) and
        /// `.never` (sent fine, no reply ever arrives).
        case sendFails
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
        var shouldFail = false
        lock.lock()
        if frame["method"] as? String == "session.resume",
           let params = frame["params"] as? [String: Any], let sessionId = params["session_id"] as? String,
           case .sendFails? = resumeBehaviors[sessionId] {
            shouldFail = true
        } else {
            sentFrames.append(frame)
            if frame["method"] as? String == "session.resume", let id = frame["id"] as? Int,
               let params = frame["params"] as? [String: Any], let sessionId = params["session_id"] as? String,
               let behavior = resumeBehaviors[sessionId] {
                switch behavior {
                case .ok(let liveSessionId, let subscriptionId, let prompts):
                    pendingItems.append(.frame([
                        "jsonrpc": "2.0", "id": id,
                        "result": ["session_id": liveSessionId ?? sessionId, "subscription_id": subscriptionId, "prompts": prompts],
                    ]))
                case .refused(let reason):
                    pendingItems.append(.frame(["jsonrpc": "2.0", "id": id, "error": ["code": -1, "message": reason]]))
                case .never, .sendFails:
                    break
                }
            }
        }
        lock.unlock()
        if shouldFail { throw URLError(.networkConnectionLost) }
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
        lock.lock(); let isDropped = dropped; lock.unlock()
        // Round-4 item 1 test support: once a connection has been dropped (`simulateServerDrop`),
        // ANY subsequent ping also fails — reproducing "the ping on the dead connection fails"
        // regardless of the configured `pingBehavior`, the same way a real dead socket would
        // fail every operation, not just `receive()`.
        if isDropped { throw URLError(.networkConnectionLost) }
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

    // MARK: - Item 6: backoff only resets after the first received frame

    func testBackoffOnlyResetsAfterTheFirstActuallyReceivedFrame() async throws {
        let neverProduces1 = FakePromptConnection(resumeBehaviors: ["s1": .never])
        let neverProduces2 = FakePromptConnection(resumeBehaviors: ["s1": .never])
        let repliesNow = FakePromptConnection(resumeBehaviors: ["s1": .ok(prompts: [approvalPayload(id: "p1")])])
        let repliesAgain = FakePromptConnection(resumeBehaviors: ["s1": .ok(prompts: [approvalPayload(id: "p2")])])
        let transport = FakePromptTransport(connections: [neverProduces1, neverProduces2, repliesNow, repliesAgain])
        let subject = watcher(transport, minReconnectDelaySeconds: 1, maxReconnectDelaySeconds: 100, resumeTimeoutSeconds: 1)
        var latest: [String: [HuddleRequest]] = [:]
        subject.onChange = { latest = $0 }
        subject.watch(sessionIds: ["s1"])
        try await waitFor { transport.connectCount == 1 }

        let t0 = Date()
        neverProduces1.simulateServerDrop()  // dies having never produced a single frame
        try await waitFor(timeout: 5) { transport.connectCount == 2 }
        XCTAssertGreaterThan(Date().timeIntervalSince(t0), 0.7, "the ~1s minimum delay")

        let t1 = Date()
        neverProduces2.simulateServerDrop()  // ALSO never produced a frame: must have doubled, not reset
        try await waitFor(timeout: 6) { transport.connectCount == 3 }
        XCTAssertGreaterThan(Date().timeIntervalSince(t1), 1.6,
                             "round-3 item 6: a \"successful\" connect() that never proved itself must not reset the backoff")

        try await waitFor { latest["s1"]?.map(\.id) == ["p1"] }  // repliesNow: the first REAL frame
        let t2 = Date()
        repliesNow.simulateServerDrop()
        try await waitFor(timeout: 4) { transport.connectCount == 4 }
        XCTAssertLessThan(Date().timeIntervalSince(t2), 1.6, "reset to ~1s now that a frame was actually received")
        try await waitFor { latest["s1"]?.map(\.id) == ["p2"] }
        subject.stop()
    }

    // MARK: - Item 7: a short drop never looks like new requests

    func testShortDropKeepsLastKnownPromptsOnChangeNeverEmptiesInBetween() async throws {
        let first = FakePromptConnection(resumeBehaviors: ["s1": .ok(prompts: [approvalPayload(id: "p1")])])
        let second = FakePromptConnection(resumeBehaviors: ["s1": .ok(prompts: [approvalPayload(id: "p2")])])
        let transport = FakePromptTransport(connections: [first, second])
        let subject = watcher(transport)
        var problems: [String?] = []
        subject.onProblem = { problems.append($0) }
        var seenS1IdLists: [[String]] = []
        subject.onChange = { seenS1IdLists.append(($0["s1"] ?? []).map(\.id)) }
        subject.watch(sessionIds: ["s1"])
        try await waitFor { seenS1IdLists.last == ["p1"] }
        first.simulateServerDrop()
        try await waitFor { transport.connectCount == 2 }
        try await waitFor { seenS1IdLists.last == ["p2"] }
        XCTAssertFalse(seenS1IdLists.contains([]), "onChange must never empty and refill for a short drop")
        XCTAssertTrue(problems.contains { $0 != nil }, "a dropped socket reports a plain sentence while reconnecting")
        if case .some(let lastProblem) = problems.last {
            XCTAssertNil(lastProblem, "and clears it once re-attached")
        } else {
            XCTFail("onProblem was never called")
        }
        subject.stop()
    }

    /// Round-3 item 7: "if a re-attach is refused, drop that session's prompts." `onChange`'s own
    /// documented contract ("a session no longer listed here was never attached, or has none open
    /// right now") makes an ABSENT key equivalent to an empty one — `markAttachFailed` removes the
    /// dictionary entry rather than setting `[]`, so this checks for either.
    func testReAttachThatIsRefusedDropsThatSessionsStalePrompts() async throws {
        let first = FakePromptConnection(resumeBehaviors: ["s1": .ok(prompts: [approvalPayload(id: "p1")])])
        let second = FakePromptConnection(resumeBehaviors: ["s1": .refused()])
        let transport = FakePromptTransport(connections: [first, second])
        let subject = watcher(transport)
        var latest: [String: [HuddleRequest]] = [:]
        subject.onChange = { latest = $0 }
        subject.watch(sessionIds: ["s1"])
        try await waitFor { latest["s1"]?.map(\.id) == ["p1"] }
        first.simulateServerDrop()
        try await waitFor { transport.connectCount == 2 }
        try await waitFor { (latest["s1"] ?? []).isEmpty }
        subject.stop()
    }

    // MARK: - Item 8: a dead socket is noticed via a native WS ping

    func testADeadSocketIsNoticedViaAPingThatNeverGetsItsPong() async throws {
        let first = FakePromptConnection(resumeBehaviors: ["s1": .ok(prompts: [approvalPayload(id: "p1")])],
                                         pingBehavior: .hangs)
        let second = FakePromptConnection(resumeBehaviors: ["s1": .ok(prompts: [approvalPayload(id: "p1")])])
        let transport = FakePromptTransport(connections: [first, second])
        let subject = watcher(transport, pingIntervalSeconds: 1, pingTimeoutSeconds: 1)
        var latest: [String: [HuddleRequest]] = [:]
        subject.onChange = { latest = $0 }
        subject.watch(sessionIds: ["s1"])
        try await waitFor { latest["s1"]?.map(\.id) == ["p1"] }
        try await waitFor(timeout: 5) { transport.connectCount == 2 }
        XCTAssertGreaterThan(first.closeCount, 0, "the ping timeout path closes the unresponsive connection")
        subject.stop()
    }

    func testAHealthyPingNeverCausesADisconnect() async throws {
        let connection = FakePromptConnection(resumeBehaviors: ["s1": .ok(prompts: [approvalPayload(id: "p1")])],
                                              pingBehavior: .succeeds)
        let transport = FakePromptTransport(connections: [connection])
        let subject = watcher(transport, pingIntervalSeconds: 1, pingTimeoutSeconds: 1)
        var latest: [String: [HuddleRequest]] = [:]
        subject.onChange = { latest = $0 }
        subject.watch(sessionIds: ["s1"])
        try await waitFor { latest["s1"]?.map(\.id) == ["p1"] }
        try await Task.sleep(nanoseconds: 2_500_000_000)  // a couple of healthy ping intervals pass
        XCTAssertEqual(transport.connectCount, 1, "a ping that gets its pong never reconnects")
        subject.stop()
    }

    // MARK: - Item 9: one undecodable frame is skipped, the connection always closes on drop

    func testOneUndecodableFrameIsSkippedNotFatal() async throws {
        let connection = FakePromptConnection(resumeBehaviors: ["s1": .ok()])
        let subject = watcher(FakePromptTransport(connections: [connection]))
        var latest: [String: [HuddleRequest]] = [:]
        subject.onChange = { latest = $0 }
        subject.watch(sessionIds: ["s1"])
        try await waitFor { connection.sentMethods().contains("session.resume") }
        connection.pushUndecodableFrame()
        connection.pushEvent(eventFrame(type: "approval.request", sessionId: "s1", payload: approvalPayload(id: "p1")))
        try await waitFor { latest["s1"]?.map(\.id) == ["p1"] }
        XCTAssertEqual(connection.closeCount, 0, "one bad frame never ends the connection")
        subject.stop()
    }

    func testHandleDisconnectAlwaysClosesTheDyingConnection() async throws {
        let first = FakePromptConnection(resumeBehaviors: ["s1": .ok()])
        let second = FakePromptConnection(resumeBehaviors: ["s1": .ok()])
        let transport = FakePromptTransport(connections: [first, second])
        let subject = watcher(transport)
        subject.watch(sessionIds: ["s1"])
        try await waitFor { first.sentMethods().contains("session.resume") }
        first.simulateServerDrop()
        try await waitFor { transport.connectCount == 2 }
        try await waitFor { first.closeCount > 0 }
        subject.stop()
    }

    // MARK: - Item 10: session.replay_gap re-attaches immediately

    func testReplayGapReattachesImmediatelyBypassingBackoff() async throws {
        let connection = FakePromptConnection(resumeBehaviors: ["s1": .ok(prompts: [approvalPayload(id: "p1")])])
        let subject = watcher(FakePromptTransport(connections: [connection]),
                              minUnattachedRetrySeconds: 9_999, maxUnattachedRetrySeconds: 9_999)
        var latest: [String: [HuddleRequest]] = [:]
        subject.onChange = { latest = $0 }
        subject.watch(sessionIds: ["s1"])
        try await waitFor { latest["s1"]?.map(\.id) == ["p1"] }
        connection.setResumeBehavior(.ok(prompts: [approvalPayload(id: "p2")]), for: "s1")
        connection.pushEvent(eventFrame(type: "session.replay_gap", sessionId: "s1"))
        try await waitFor { connection.sentMethods().filter { $0 == "session.resume" }.count == 2 }
        try await waitFor { latest["s1"]?.map(\.id) == ["p2"] }
        subject.stop()
    }

    /// Round-3 item 1: "the reply may name another session id than asked (compression): keep the
    /// mapping so prompts land on the row that asked" — both an event tagged with the RESOLVED
    /// id, and the `HuddleRequest.sessionId` the UI/answerer sees, must point back to the ASKED id.
    func testCompressionIdMappingLandsOnTheRowThatAsked() async throws {
        let connection = FakePromptConnection(resumeBehaviors: ["s1": .ok(liveSessionId: "s1-resolved")])
        let subject = watcher(FakePromptTransport(connections: [connection]))
        var latest: [String: [HuddleRequest]] = [:]
        subject.onChange = { latest = $0 }
        subject.watch(sessionIds: ["s1"])
        try await waitFor { connection.sentMethods().contains("session.resume") }
        // The gateway tags the event with ITS OWN resolved id, never the one that was asked.
        connection.pushEvent(eventFrame(type: "approval.request", sessionId: "s1-resolved", payload: approvalPayload(id: "p1")))
        try await waitFor { latest["s1"]?.map(\.id) == ["p1"] }
        XCTAssertEqual(latest["s1"]?.first?.sessionId, "s1", "tagged with the ASKED id, for answering")
        XCTAssertNil(latest["s1-resolved"], "never surfaced under the gateway's own resolved id")
        subject.stop()
    }

    // MARK: - Item 12: expired prompts

    func testExpireOverdueRemovesOnlyPromptsPastTheirOwnDeadline() async throws {
        let connection = FakePromptConnection(resumeBehaviors: ["s1": .ok(prompts: [
            approvalPayload(id: "p1", deadlineAt: 1_000), approvalPayload(id: "p2"),
        ])])
        let subject = watcher(FakePromptTransport(connections: [connection]))
        var latest: [String: [HuddleRequest]] = [:]
        subject.onChange = { latest = $0 }
        subject.watch(sessionIds: ["s1"])
        try await waitFor { Set(latest["s1"]?.map(\.id) ?? []) == ["p1", "p2"] }
        subject.expireOverdue(now: 999)
        XCTAssertEqual(Set(latest["s1"]?.map(\.id) ?? []), ["p1", "p2"], "not due yet")
        subject.expireOverdue(now: 1_000)
        XCTAssertEqual(latest["s1"]?.map(\.id), ["p2"], "p1 crossed its own deadline_at; p2 never had one")
        subject.stop()
    }

    func testExpireOverdueWithNothingDueIsANoOp() async throws {
        let connection = FakePromptConnection(resumeBehaviors: ["s1": .ok(prompts: [approvalPayload(id: "p1")])])
        let subject = watcher(FakePromptTransport(connections: [connection]))
        var changeCount = 0
        var latest: [String: [HuddleRequest]] = [:]
        subject.onChange = { changeCount += 1; latest = $0 }
        subject.watch(sessionIds: ["s1"])
        try await waitFor { latest["s1"]?.map(\.id) == ["p1"] }
        let countBefore = changeCount
        subject.expireOverdue(now: 2_000_000_000)  // far future, but p1 never had a deadline at all
        XCTAssertEqual(changeCount, countBefore, "nothing with a deadline was due: no spurious onChange")
        subject.stop()
    }

    // MARK: - Item 13: a `+` in the token is percent-encoded

    func testTokenWithAPlusIsPercentEncodedInTheConnectedURL() async throws {
        let connection = FakePromptConnection(resumeBehaviors: ["s1": .ok()])
        let transport = FakePromptTransport(connections: [connection])
        let subject = PromptWatcher(baseURL: URL(string: "https://dash.example.com")!,
                                    tokenProvider: { "abc+def/==" }, transport: transport)
        subject.watch(sessionIds: ["s1"])
        try await waitFor { !transport.connectedURLs.isEmpty }
        XCTAssertEqual(transport.connectedURLs[0].query, "token=abc%2Bdef/==",
                       "never a bare + the server could misread as a space")
        subject.stop()
    }

    // MARK: - Detach, stop, tokens never leaking

    func testDroppingAWatchedSessionDetachesWithoutAnEndReason() async throws {
        let connection = FakePromptConnection(resumeBehaviors: ["s1": .ok(subscriptionId: "sub-7")])
        let subject = watcher(FakePromptTransport(connections: [connection]))
        subject.watch(sessionIds: ["s1"])
        try await waitFor { connection.sentMethods().contains("session.resume") }
        subject.watch(sessionIds: [])  // s1 drops out of the watched set
        try await waitFor { connection.sentMethods().contains("session.detach") }
        let detachFrame = connection.sentFrames.first { $0["method"] as? String == "session.detach" }
        let params = try XCTUnwrap(detachFrame?["params"] as? [String: Any])
        XCTAssertEqual(params["session_id"] as? String, "s1")
        XCTAssertEqual(params["subscription_id"] as? String, "sub-7")
        XCTAssertEqual(Set(params.keys), ["session_id", "subscription_id"], "never an end_reason")
        subject.stop()
    }

    func testTokensNeverAppearInOnProblem() async throws {
        struct FakeTokenError: Error, LocalizedError {
            var errorDescription: String? { "token abc123SECRET expired" }
        }
        let subject = PromptWatcher(
            baseURL: URL(string: "https://dash.example.com")!,
            tokenProvider: { throw FakeTokenError() },
            transport: FakePromptTransport(connections: []), minReconnectDelaySeconds: 0, maxReconnectDelaySeconds: 1,
            resumeTimeoutSeconds: 1
        )
        var problems: [String?] = []
        subject.onProblem = { problems.append($0) }
        subject.watch(sessionIds: ["s1"])
        try await waitFor { !problems.isEmpty }
        guard let firstProblemCall = problems.first else { return XCTFail("onProblem was never called") }
        let message = try XCTUnwrap(firstProblemCall)
        XCTAssertFalse(message.contains("abc123SECRET"), "never echoes the raw error text")
        subject.stop()
    }

    func testStopClosesTheConnectionAndNeverReconnectsAfter() async throws {
        let connection = FakePromptConnection(resumeBehaviors: ["s1": .ok()])
        let transport = FakePromptTransport(connections: [connection])
        let subject = watcher(transport)
        subject.watch(sessionIds: ["s1"])
        try await waitFor { connection.sentMethods().contains("session.resume") }
        subject.stop()
        try await waitFor { connection.closeCount > 0 }
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(transport.connectCount, 1, "stop() never reconnects")
    }

    // MARK: - Round 4, item 1: every drop handled twice

    func testOneDropGivesExactlyOneNewConnectAndOneDoubling() async throws {
        let first = FakePromptConnection(resumeBehaviors: ["s1": .ok(prompts: [approvalPayload(id: "p1")])])
        let second = FakePromptConnection(resumeBehaviors: ["s1": .ok(prompts: [approvalPayload(id: "p1")])])
        let transport = FakePromptTransport(connections: [first, second])
        let subject = watcher(transport, minReconnectDelaySeconds: 1, maxReconnectDelaySeconds: 100)
        var latest: [String: [HuddleRequest]] = [:]
        subject.onChange = { latest = $0 }
        subject.watch(sessionIds: ["s1"])
        try await waitFor { latest["s1"]?.map(\.id) == ["p1"] }
        first.simulateServerDrop()
        try await waitFor { transport.connectCount == 2 }
        // Enough time for an (unfixed) duplicate, un-cancelled reconnect timer to also fire.
        try await Task.sleep(nanoseconds: 500_000_000)
        XCTAssertEqual(transport.connectCount, 2, "exactly one reconnect for one underlying drop")
        subject.stop()
    }

    /// Round-4 item 1: a dead connection's own PING failing (the brief's exact trigger — a ping
    /// task merely `.cancel()`-ed, never actually stopped mid-sleep) must not ALSO schedule its
    /// own reconnect once the read loop has already handled the same drop; and once the new
    /// connection is up and healthy, a late straggling error from the OLD one must change nothing.
    func testALateErrorFromTheOldConnectionAfterTheNewOneIsUpChangesNothing() async throws {
        let first = FakePromptConnection(resumeBehaviors: ["s1": .ok(prompts: [approvalPayload(id: "p1")])])
        let second = FakePromptConnection(resumeBehaviors: ["s1": .ok(prompts: [approvalPayload(id: "p2")])])
        let transport = FakePromptTransport(connections: [first, second])
        // pingIntervalSeconds: 0 — the ping loop keeps retrying essentially continuously, so once
        // `first` is dropped (closed), its very next ping (whether from a cancelled-but-still-
        // running task, or simply racing the read loop) fails too, right around the same drop.
        let subject = watcher(transport, minReconnectDelaySeconds: 1, maxReconnectDelaySeconds: 100,
                              pingIntervalSeconds: 0, pingTimeoutSeconds: 1)
        var latest: [String: [HuddleRequest]] = [:]
        subject.onChange = { latest = $0 }
        subject.watch(sessionIds: ["s1"])
        try await waitFor { latest["s1"]?.map(\.id) == ["p1"] }
        first.simulateServerDrop()
        try await waitFor { transport.connectCount == 2 }
        try await waitFor { latest["s1"]?.map(\.id) == ["p2"] }
        try await Task.sleep(nanoseconds: 300_000_000)  // let any stray late error from `first` surface
        XCTAssertEqual(transport.connectCount, 2, "a stale error from the OLD connection must never reconnect again")
        XCTAssertEqual(latest["s1"]?.map(\.id), ["p2"], "the new connection's prompts must survive a late stale error")
        subject.stop()
    }

    // MARK: - Round 4, item 2: a failed send is not a refusal

    func testSendFailureDuringResumeIsTreatedAsADroppedSocketNotARefusal() async throws {
        let first = FakePromptConnection(resumeBehaviors: ["s1": .sendFails])
        let second = FakePromptConnection(resumeBehaviors: ["s1": .ok(prompts: [approvalPayload(id: "p1")])])
        let transport = FakePromptTransport(connections: [first, second])
        let subject = watcher(transport, minReconnectDelaySeconds: 0)
        var latest: [String: [HuddleRequest]] = [:]
        subject.onChange = { latest = $0 }
        subject.watch(sessionIds: ["s1"])
        try await waitFor { transport.connectCount == 2 }  // the send failure tore `first` down entirely
        try await waitFor { latest["s1"]?.map(\.id) == ["p1"] }  // `second` attaches normally
        subject.stop()
    }

    func testResumeTimeoutKeepsPromptsOnlyARealRefusalDropsThem() async throws {
        let first = FakePromptConnection(resumeBehaviors: ["s1": .ok(prompts: [approvalPayload(id: "p1")])])
        let second = FakePromptConnection(resumeBehaviors: ["s1": .never])
        let transport = FakePromptTransport(connections: [first, second])
        let subject = watcher(transport, resumeTimeoutSeconds: 1)
        var latest: [String: [HuddleRequest]] = [:]
        subject.onChange = { latest = $0 }
        subject.watch(sessionIds: ["s1"])
        try await waitFor { latest["s1"]?.map(\.id) == ["p1"] }
        first.simulateServerDrop()
        try await waitFor { transport.connectCount == 2 }
        try await Task.sleep(nanoseconds: 1_500_000_000)  // past the 1s resume timeout, no reply ever comes
        XCTAssertEqual(latest["s1"]?.map(\.id), ["p1"], "a TIMEOUT must keep the last known prompts, unlike a refusal")
        subject.stop()
    }

    // MARK: - Round 4, item 3: false problem line

    func testNoFalseProblemLineWhenAddingABrandNewSessionToAHealthySocket() async throws {
        let connection = FakePromptConnection(resumeBehaviors: [
            "s1": .ok(prompts: [approvalPayload(id: "p1")]), "s2": .ok(prompts: [approvalPayload(id: "p2")]),
        ])
        let subject = watcher(FakePromptTransport(connections: [connection]))
        var latest: [String: [HuddleRequest]] = [:]
        subject.onChange = { latest = $0 }
        var problems: [String?] = []
        subject.onProblem = { problems.append($0) }
        subject.watch(sessionIds: ["s1"])
        try await waitFor { latest["s1"]?.map(\.id) == ["p1"] }
        problems.removeAll()  // ignore anything from the initial connect/attach dance
        subject.watch(sessionIds: ["s1", "s2"])  // s2 is brand new, never attempted before
        try await waitFor { latest["s2"]?.map(\.id) == ["p2"] }
        XCTAssertFalse(problems.contains { $0 != nil },
                       "a brand-new id's own first attach must never flash 'Can't read requests'")
        subject.stop()
    }

    // MARK: - Round 4, item 4: expiry stops while offline

    /// Round-4 item 4: the sweep must keep running the whole time a session is disconnected, not
    /// just while a connection happens to be up. `minReconnectDelaySeconds` is set absurdly high
    /// so NO reconnect can possibly succeed in time — only the independent sweep loop could
    /// remove this overdue prompt within the test's timeout.
    func testExpirySweepKeepsRunningWhileDisconnected() async throws {
        let connection = FakePromptConnection(resumeBehaviors: ["s1": .ok(prompts: [approvalPayload(id: "p1", deadlineAt: 1_000.2)])])
        let transport = FakePromptTransport(connections: [connection])
        let clock = TestClock(1_000)
        let subject = watcher(transport, minReconnectDelaySeconds: 9_999, expirySweepIntervalSeconds: 1, clock: clock.provider())
        var latest: [String: [HuddleRequest]] = [:]
        subject.onChange = { latest = $0 }
        subject.watch(sessionIds: ["s1"])
        try await waitFor { latest["s1"]?.map(\.id) == ["p1"] }
        connection.simulateServerDrop()  // disconnected for the rest of this test (9999s reconnect delay)
        clock.advance(by: 1)  // past p1's deadline_at (1000.2)
        try await waitFor(timeout: 3) { (latest["s1"] ?? []).isEmpty }
        subject.stop()
    }

    /// Round-4 item 4: a prompt kept across a drop (round-3 item 7) whose `deadline_at` elapsed
    /// WHILE disconnected must disappear the moment the socket comes back, not up to
    /// `expirySweepIntervalSeconds` later — `expirySweepIntervalSeconds` is set absurdly high so
    /// only the immediate post-reconnect sweep (not the periodic loop) could clear it in time.
    func testExpirySweepsOnceImmediatelyAfterAReconnectSucceeds() async throws {
        let first = FakePromptConnection(resumeBehaviors: ["s1": .ok(prompts: [approvalPayload(id: "p1", deadlineAt: 1_000.1)])])
        let second = FakePromptConnection(resumeBehaviors: ["s1": .ok()])  // the fresh snapshot itself reports nothing open
        let transport = FakePromptTransport(connections: [first, second])
        let clock = TestClock(1_000)
        let subject = watcher(transport, minReconnectDelaySeconds: 0, expirySweepIntervalSeconds: 9_999, clock: clock.provider())
        var latest: [String: [HuddleRequest]] = [:]
        subject.onChange = { latest = $0 }
        subject.watch(sessionIds: ["s1"])
        try await waitFor { latest["s1"]?.map(\.id) == ["p1"] }
        clock.advance(by: 1)  // now 1001, past p1's deadline_at (1000.1) — nothing settles it server-side
        first.simulateServerDrop()
        try await waitFor(timeout: 3) { (latest["s1"] ?? []).isEmpty }
        subject.stop()
    }

    // MARK: - Round 4, item 5: subscription left behind

    /// Round-4 item 5: an id that leaves the watched set while its OWN `session.resume` has
    /// already been sent (but not yet replied to) must still be detached once that reply names a
    /// subscription — otherwise the gateway keeps thinking this connection is subscribed forever.
    /// Both `watch` calls run with no `await` between them (synchronous method calls), so s1's
    /// resume is provably still in flight (its id sits in `pendingResumeRpcIds`, unread) when it
    /// leaves the watched set — deterministic, not a timing race.
    func testLeavingTheWatchedSetWhileResumeIsInFlightStillDetaches() async throws {
        let connection = FakePromptConnection(resumeBehaviors: [
            "s0": .ok(prompts: [approvalPayload(id: "p0")]), "s1": .ok(subscriptionId: "sub-9"),
        ])
        let subject = watcher(FakePromptTransport(connections: [connection]))
        var latest: [String: [HuddleRequest]] = [:]
        subject.onChange = { latest = $0 }
        subject.watch(sessionIds: ["s0"])
        try await waitFor { latest["s0"]?.map(\.id) == ["p0"] }  // the connection is fully up
        subject.watch(sessionIds: ["s0", "s1"])  // s1's resume is sent (synchronously registered)...
        subject.watch(sessionIds: ["s0"])  // ...then s1 leaves again before its reply is ever read
        try await waitFor { connection.sentMethods().contains("session.detach") }
        let detachFrame = connection.sentFrames.first { $0["method"] as? String == "session.detach" }
        let params = try XCTUnwrap(detachFrame?["params"] as? [String: Any])
        XCTAssertEqual(params["session_id"] as? String, "s1")
        XCTAssertEqual(params["subscription_id"] as? String, "sub-9")
        XCTAssertEqual(Set(params.keys), ["session_id", "subscription_id"], "never an end_reason")
        subject.stop()
    }

    // MARK: - Round 4, item 6: sendPing's handler firing twice must never crash

    /// `firstCallOnlyContinuation` (used by `URLSessionPromptConnection.ping()`) exercised
    /// directly: a real `URLSessionWebSocketTask` can't be made to double-invoke its completion
    /// handler on demand from a unit test, so this proves the GUARD itself with a fake `register`
    /// closure that deliberately calls back twice — reaching the assertions at all, without a
    /// crash, already proves the second call never resumes an already-resumed continuation.
    func testFirstCallOnlyContinuationIgnoresEveryCallAfterTheFirst() async throws {
        struct SecondCallError: Error {}
        var sawSecondCallAttempt = false
        let value = try await firstCallOnlyContinuation { (completion: @escaping (Result<Int, Error>) -> Void) in
            completion(.success(42))
            sawSecondCallAttempt = true
            completion(.failure(SecondCallError()))  // a stray second call — must be silently dropped
        }
        XCTAssertEqual(value, 42, "only the first call's result is ever used")
        XCTAssertTrue(sawSecondCallAttempt, "reaching this line at all already proves no crash happened")
    }
}
#endif
