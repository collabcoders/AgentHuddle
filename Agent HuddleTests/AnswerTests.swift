#if canImport(HuddleCore)
import HuddleCore
#else
@testable import Agent_Huddle
#endif
import XCTest

/// Owned by the answer lane; seeded with real coverage of the round-2 contract rewrite
/// (real `approval.respond`/`clarify.respond` shapes, missing-id validation, multi-select
/// encoding). The answer lane extends this suite with `App/Answer` socket coverage.
final class AnswerTests: XCTestCase {
    private func permissionRequest(sessionId: String? = "s1", generation: Int? = 2) -> HuddleRequest {
        HuddleRequest(id: "p1", agentId: "a1", kind: .permission, summary: "Bash: x", detail: nil,
                      choices: ["once", "deny", "session", "always"], question: nil, multiSelect: false, hasJobs: false,
                      sessionId: sessionId, executionGeneration: generation, createdAt: 0)
    }

    private func questionRequest(multiSelect: Bool = false, sessionId: String? = "s1", generation: Int? = 2) -> HuddleRequest {
        HuddleRequest(id: "q1", agentId: "a1", kind: .question, summary: "Pick", detail: nil,
                      choices: ["A", "B"], question: "Pick", multiSelect: multiSelect, hasJobs: false,
                      sessionId: sessionId, executionGeneration: generation, createdAt: 0)
    }

    func testApprovalRespondShapeMatchesCanonicalApprovalParams() throws {
        let frame = try AnswerFrames.approvalRespond(request: permissionRequest(), choice: "deny", sessionId: "s1", rpcId: 7)
        XCTAssertEqual(frame["jsonrpc"] as? String, "2.0")
        XCTAssertEqual(frame["id"] as? Int, 7)
        XCTAssertEqual(frame["method"] as? String, "approval.respond")
        let params = try XCTUnwrap(frame["params"] as? [String: Any])
        XCTAssertEqual(params["session_id"] as? String, "s1")
        XCTAssertEqual(params["execution_generation"] as? Int, 2)
        XCTAssertEqual(params["prompt_id"] as? String, "p1")
        XCTAssertEqual(params["choice"] as? String, "deny")
        XCTAssertNil(params["allow"])
        XCTAssertNil(params["note"])
    }

    func testApprovalRespondSendsTheSessionIdArgumentNeverTheRequestsOwn() throws {
        // Round-3 item 11: the request's own `sessionId` ("s1") must play no part once an
        // explicit `sessionId` is given — only a connection's own resolved id is trustworthy.
        let frame = try AnswerFrames.approvalRespond(request: permissionRequest(sessionId: "s1"), choice: "deny",
                                                     sessionId: "s1-resolved", rpcId: 7)
        let params = try XCTUnwrap(frame["params"] as? [String: Any])
        XCTAssertEqual(params["session_id"] as? String, "s1-resolved")
    }

    func testClarifyRespondShapeMatchesClarifyRespondParams() throws {
        let frame = try AnswerFrames.clarifyRespond(request: questionRequest(), answer: "A", sessionId: "s1", rpcId: 1)
        XCTAssertEqual(frame["method"] as? String, "clarify.respond")
        let params = try XCTUnwrap(frame["params"] as? [String: Any])
        XCTAssertEqual(params["answer"] as? String, "A")
        XCTAssertNil(params["answers"])
    }

    func testMultiSelectEncodingIsAJsonArrayString() {
        let encoded = AnswerFrames.encodeMultiSelect(["staging", "prod", "staging"])
        XCTAssertEqual(encoded, "[\"staging\",\"prod\"]")
    }

    func testFrameDispatchesPermissionAndQuestionCorrectly() throws {
        let permissionFrame = try AnswerFrames.frame(for: permissionRequest(), answer: .choice("once"), sessionId: "s1", rpcId: 1)
        XCTAssertEqual(permissionFrame["method"] as? String, "approval.respond")
        let questionFrame = try AnswerFrames.frame(for: questionRequest(multiSelect: true), answer: .multiChoice(["A"]),
                                                   sessionId: "s1", rpcId: 2)
        XCTAssertEqual(questionFrame["method"] as? String, "clarify.respond")
        let params = try XCTUnwrap(questionFrame["params"] as? [String: Any])
        XCTAssertEqual(params["answer"] as? String, "[\"A\"]")
    }

    func testMissingSessionIdIsAVisibleFailureNeverSentAsEmptyString() {
        XCTAssertThrowsError(try AnswerFrames.approvalRespond(request: permissionRequest(), choice: "once", sessionId: "", rpcId: 1)) {
            XCTAssertEqual($0 as? AnswerFrameError, .missingSessionId)
        }
    }

    func testMissingExecutionGenerationIsAVisibleFailureNeverSentAsZero() {
        XCTAssertThrowsError(try AnswerFrames.approvalRespond(request: permissionRequest(generation: nil), choice: "once",
                                                              sessionId: "s1", rpcId: 1)) {
            XCTAssertEqual($0 as? AnswerFrameError, .missingExecutionGeneration)
        }
    }

    func testUnsupportedCombinationThrows() {
        XCTAssertThrowsError(try AnswerFrames.frame(for: permissionRequest(), answer: .multiChoice(["x"]), sessionId: "s1", rpcId: 1)) {
            XCTAssertEqual($0 as? AnswerFrameError, .unsupportedCombination)
        }
    }

    // MARK: - Handshake (round 3: session.resume, gateway.ready, reply matching)

    func testSessionResumeShapeMatchesCanonicalResumeParams() {
        let frame = AnswerFrames.sessionResume(sessionId: "s1", rpcId: 4)
        XCTAssertEqual(frame["jsonrpc"] as? String, "2.0")
        XCTAssertEqual(frame["id"] as? Int, 4)
        XCTAssertEqual(frame["method"] as? String, "session.resume")
        let params = frame["params"] as? [String: Any]
        XCTAssertEqual(params?["session_id"] as? String, "s1")
        XCTAssertEqual(params?["omit_messages"] as? Bool, true, "never downloads the full transcript to send/watch an answer")
    }

    func testSessionDetachShapeNeverCarriesAnEndReason() throws {
        let frame = AnswerFrames.sessionDetach(sessionId: "s1", subscriptionId: "sub-1", rpcId: 5)
        XCTAssertEqual(frame["jsonrpc"] as? String, "2.0")
        XCTAssertEqual(frame["id"] as? Int, 5)
        XCTAssertEqual(frame["method"] as? String, "session.detach")
        let params = try XCTUnwrap(frame["params"] as? [String: Any])
        XCTAssertEqual(params["session_id"] as? String, "s1")
        XCTAssertEqual(params["subscription_id"] as? String, "sub-1")
        XCTAssertEqual(Set(params.keys), ["session_id", "subscription_id"],
                       "no end_reason: that would close the session for every other viewer")
    }

    func testIsGatewayReadyRecognisesTheUnsolicitedReadyEvent() {
        let ready: [String: Any] = ["jsonrpc": "2.0", "method": "event",
                                     "params": ["type": "gateway.ready", "skin_etag": "x"]]
        XCTAssertTrue(AnswerFrames.isGatewayReady(ready))
        XCTAssertFalse(AnswerFrames.isGatewayReady(["jsonrpc": "2.0", "method": "event",
                                                     "params": ["type": "clarify.request"]]))
        XCTAssertFalse(AnswerFrames.isGatewayReady(["jsonrpc": "2.0", "id": 1, "result": [:]]))
    }

    func testMatchedReplySkipsUnrelatedFramesAndMatchesByRpcId() {
        let event: [String: Any] = ["jsonrpc": "2.0", "method": "event", "params": ["type": "clarify.request"]]
        XCTAssertNil(AnswerFrames.matchedReply(rpcId: 7, in: event))
        let otherReply: [String: Any] = ["jsonrpc": "2.0", "id": 3, "result": ["status": "resolved", "prompt_id": "p1"]]
        XCTAssertNil(AnswerFrames.matchedReply(rpcId: 7, in: otherReply))
        let mine: [String: Any] = ["jsonrpc": "2.0", "id": 7, "result": ["status": "resolved", "prompt_id": "p1"]]
        guard case .result(let result) = AnswerFrames.matchedReply(rpcId: 7, in: mine) else {
            return XCTFail("expected a matched result")
        }
        XCTAssertEqual(result["status"] as? String, "resolved")
    }

    func testMatchedReplyReadsTheGatewaysOwnErrorReason() {
        let refusal: [String: Any] = ["jsonrpc": "2.0", "id": 9,
                                       "error": ["code": 4001, "message": "stale_generation"]]
        guard case .error(let reason) = AnswerFrames.matchedReply(rpcId: 9, in: refusal) else {
            return XCTFail("expected a matched error")
        }
        XCTAssertEqual(reason, "stale_generation")
    }

    func testReceiptReadsResolvedAndAlreadyResolvedNeverGuessesAnythingElse() {
        XCTAssertEqual(AnswerFrames.receipt(from: ["status": "resolved", "prompt_id": "p1"]), .resolved)
        XCTAssertEqual(AnswerFrames.receipt(from: ["status": "already_resolved", "prompt_id": "p1"]), .alreadyResolved)
        XCTAssertNil(AnswerFrames.receipt(from: ["status": "something_new", "prompt_id": "p1"]))
        XCTAssertNil(AnswerFrames.receipt(from: [:]))
    }
}

#if canImport(HuddleCore)
// Linux: `AnswerSocket` is an App-layer type (`URLSessionWebSocketTask`), not part of the
// Linux-compiled `HuddleCore` package (like `SnapshotRunnerTests`); this suite only runs via
// Xcode on macOS.
#else
import Foundation

/// A scripted fake `AnswerConnection`: `send` looks up a reaction for the frame's `method` and
/// queues the matching reply under the SAME frame `id` (never a hardcoded id — `AnswerSocket`'s
/// rpc-id counter is shared across concurrent `respond` calls, so a fixed id would not survive
/// `testTwoAnswersAtTheSameTimeDoNotCrossWire`). `leadingEvents` are returned before any reaction,
/// simulating unrelated activity arriving first.
final class FakeAnswerConnection: AnswerConnection, @unchecked Sendable {
    enum Reaction {
        case ok, resolved, alreadyResolved
        /// Round-3 item 11: `session.resume`'s reply names a DIFFERENT session id than asked
        /// (a compression continuation resolved to its lineage root) — only meaningful for
        /// `session.resume`'s own reaction.
        case okResolvedTo(String)
        case error(String)
        /// The reply never comes, and the socket drops right after this send (the NEXT `receive`
        /// throws) — distinct from `.never`, where the socket stays open but silent.
        case drop
        /// No reply is ever queued and the connection never drops on its own: exercises
        /// `AnswerSocket`'s own 10s-in-production (shortened in tests) reply timeout.
        case never
    }

    private(set) var sentFrames: [[String: Any]] = []
    private(set) var closed = false
    private var pendingEvents: [[String: Any]]
    private var failNextReceive = false
    private let repliesByMethod: [String: Reaction]
    private let lock = NSLock()

    init(leadingEvents: [[String: Any]] = [], repliesByMethod: [String: Reaction]) {
        self.pendingEvents = leadingEvents
        self.repliesByMethod = repliesByMethod
    }

    func send(_ frame: [String: Any]) async throws {
        lock.lock()
        defer { lock.unlock() }
        sentFrames.append(frame)
        guard let method = frame["method"] as? String, let id = frame["id"] as? Int,
              let reaction = repliesByMethod[method] else { return }
        switch reaction {
        case .ok:
            pendingEvents.append(["jsonrpc": "2.0", "id": id, "result": ["session_id": "s1"]])
        case .okResolvedTo(let resolvedSessionId):
            pendingEvents.append(["jsonrpc": "2.0", "id": id, "result": ["session_id": resolvedSessionId]])
        case .resolved:
            pendingEvents.append(["jsonrpc": "2.0", "id": id, "result": ["status": "resolved", "prompt_id": "p1"]])
        case .alreadyResolved:
            pendingEvents.append(["jsonrpc": "2.0", "id": id, "result": ["status": "already_resolved", "prompt_id": "p1"]])
        case .error(let reason):
            pendingEvents.append(["jsonrpc": "2.0", "id": id, "error": ["code": 4001, "message": reason]])
        case .drop:
            failNextReceive = true
        case .never:
            break
        }
    }

    func receive() async throws -> [String: Any] {
        while true {
            lock.lock()
            if !pendingEvents.isEmpty {
                let frame = pendingEvents.removeFirst()
                lock.unlock()
                return frame
            }
            if failNextReceive {
                failNextReceive = false
                lock.unlock()
                throw URLError(.networkConnectionLost)
            }
            lock.unlock()
            try await Task.sleep(nanoseconds: 5_000_000)
        }
    }

    func close() async {
        lock.lock(); closed = true; lock.unlock()
    }
}

/// Reproduces a `URLSessionWebSocketTask.receive()` that ignores `Task` cancellation outright: its
/// `receive()` loop is a synchronous `Thread.sleep` (never an `await` that checks cooperative
/// cancellation), so cancelling the `Task` awaiting it does nothing on its own — only `close()`
/// (`wasClosed`) makes it throw. `send` queues an immediate `session.resume` reply so the
/// handshake clears normally; the real answer's reply never comes, by design.
final class NeverCancelsConnection: AnswerConnection, @unchecked Sendable {
    private let lock = NSLock()
    private var pendingEvents: [[String: Any]] = []
    private(set) var wasClosed = false

    func send(_ frame: [String: Any]) async throws {
        lock.lock()
        defer { lock.unlock() }
        if frame["method"] as? String == "session.resume", let id = frame["id"] as? Int {
            pendingEvents.append(["jsonrpc": "2.0", "id": id, "result": ["session_id": "s1"]])
        }
    }

    func receive() async throws -> [String: Any] {
        while true {
            lock.lock()
            if !pendingEvents.isEmpty {
                let frame = pendingEvents.removeFirst()
                lock.unlock()
                return frame
            }
            if wasClosed {
                lock.unlock()
                throw URLError(.networkConnectionLost)
            }
            lock.unlock()
            Thread.sleep(forTimeInterval: 0.01)
        }
    }

    func close() async {
        lock.lock(); wasClosed = true; lock.unlock()
    }
}

/// Hands out `connections` in order, one per `connect(to:)` call (answer lane's "connect on
/// demand" — one fresh connection per attempt, including the one retry).
final class FakeAnswerTransport: AnswerTransport, @unchecked Sendable {
    private var connections: [AnswerConnection]
    private(set) var connectCount = 0
    /// Round-3 item 13: lets a test assert the actual URL `webSocketURL` built, e.g. that a `+`
    /// in the token came out percent-encoded.
    private(set) var connectedURLs: [URL] = []
    private let lock = NSLock()

    init(connections: [AnswerConnection]) {
        self.connections = connections
    }

    func connect(to url: URL) async throws -> AnswerConnection {
        lock.lock()
        defer { lock.unlock() }
        connectCount += 1
        connectedURLs.append(url)
        guard !connections.isEmpty else { throw URLError(.cannotConnectToHost) }
        return connections.removeFirst()
    }
}

/// `AnswerSocket`'s real wire behaviour against a scripted fake transport (answer lane): every
/// case the brief names — resolved, already resolved, refused, timeout, dropped before and after
/// sending, events arriving first, two answers at once.
final class AnswerSocketTests: XCTestCase {
    private func permissionRequest(sessionId: String? = "s1", generation: Int? = 2) -> HuddleRequest {
        HuddleRequest(id: "p1", agentId: "a1", kind: .permission, summary: "Bash: x", detail: nil,
                      choices: ["once", "deny"], question: nil, multiSelect: false, hasJobs: false,
                      sessionId: sessionId, executionGeneration: generation, createdAt: 0)
    }

    private func questionRequest() -> HuddleRequest {
        HuddleRequest(id: "q1", agentId: "a1", kind: .question, summary: "Pick", detail: nil,
                      choices: ["A", "B"], question: "Pick", multiSelect: false, hasJobs: false,
                      sessionId: "s1", executionGeneration: 2, createdAt: 0)
    }

    private func socket(_ transport: AnswerTransport, timeoutSeconds: UInt64 = 1) -> AnswerSocket {
        AnswerSocket(baseURL: URL(string: "https://dash.example.com")!, tokenProvider: { "tok" },
                     transport: transport, replyTimeoutSeconds: timeoutSeconds)
    }

    func testResolvedAnswerReturnsAnswerReceiptResolved() async throws {
        let connection = FakeAnswerConnection(repliesByMethod: ["session.resume": .ok, "approval.respond": .resolved])
        let transport = FakeAnswerTransport(connections: [connection])
        let receipt = try await socket(transport).respond(to: permissionRequest(), with: .choice("once"))
        XCTAssertEqual(receipt, .resolved)
        XCTAssertTrue(connection.closed)
        XCTAssertEqual(connection.sentFrames.map { $0["method"] as? String }, ["session.resume", "approval.respond"])
    }

    /// Round-3 item 11: `approval.respond`/`clarify.respond` never resolve a compression
    /// continuation themselves (`/opt/hermes/gateway/session_controls.py:521`,
    /// `session_authority.py:1549` — a literal dict-key lookup on whatever `session_id` THIS
    /// frame carries) — the subscription this connection actually holds lives under whatever
    /// `session.resume`'s own reply named, which this proves is what gets sent, not the asked id.
    func testAnswerSendsTheResumeRepliesResolvedSessionIdNeverTheAskedOne() async throws {
        let connection = FakeAnswerConnection(repliesByMethod: [
            "session.resume": .okResolvedTo("s1-resolved"), "approval.respond": .resolved,
        ])
        let transport = FakeAnswerTransport(connections: [connection])
        _ = try await socket(transport).respond(to: permissionRequest(sessionId: "s1"), with: .choice("once"))
        let answerFrame = try XCTUnwrap(connection.sentFrames.first { $0["method"] as? String == "approval.respond" })
        let params = try XCTUnwrap(answerFrame["params"] as? [String: Any])
        XCTAssertEqual(params["session_id"] as? String, "s1-resolved")
    }

    /// Round-3 item 13: a `+` in the token must survive as a literal `+` to the server, which
    /// means it must be PERCENT-ENCODED on the wire (`URLComponents.queryItems` would otherwise
    /// leave it bare — valid in a query per RFC 3986, but read as a space by the server's
    /// form-urlencoded query parsing).
    func testTokenWithAPlusIsPercentEncodedInTheConnectedURL() async throws {
        let connection = FakeAnswerConnection(repliesByMethod: ["session.resume": .ok, "approval.respond": .resolved])
        let transport = FakeAnswerTransport(connections: [connection])
        let withPlusToken = AnswerSocket(baseURL: URL(string: "https://dash.example.com")!,
                                         tokenProvider: { "abc+def/==" }, transport: transport, replyTimeoutSeconds: 1)
        _ = try await withPlusToken.respond(to: permissionRequest(), with: .choice("once"))
        let url = try XCTUnwrap(transport.connectedURLs.first)
        XCTAssertEqual(url.query, "token=abc%2Bdef/==", "never a bare + the server could misread as a space")
    }

    func testAlreadyResolvedAnswerReturnsAlreadyResolved() async throws {
        let connection = FakeAnswerConnection(repliesByMethod: ["session.resume": .ok, "clarify.respond": .alreadyResolved])
        let transport = FakeAnswerTransport(connections: [connection])
        let receipt = try await socket(transport).respond(to: questionRequest(), with: .choice("A"))
        XCTAssertEqual(receipt, .alreadyResolved)
    }

    func testRefusedAnswerSurfacesThePlainReasonNotTheAmbiguousMessage() async throws {
        let connection = FakeAnswerConnection(repliesByMethod: [
            "session.resume": .ok, "approval.respond": .error("stale_generation"),
        ])
        let transport = FakeAnswerTransport(connections: [connection])
        do {
            _ = try await socket(transport).respond(to: permissionRequest(), with: .choice("once"))
            XCTFail("expected a refusal")
        } catch {
            XCTAssertEqual(error.localizedDescription,
                           "This request has moved on since it was shown. Reopen it and try again.")
        }
        XCTAssertEqual(transport.connectCount, 1, "a definite refusal reply is not retried")
    }

    func testTimeoutWaitingForTheAnswersReplyNeverRetriesAndSaysCheckSlack() async throws {
        let connection = FakeAnswerConnection(repliesByMethod: ["session.resume": .ok, "approval.respond": .never])
        let transport = FakeAnswerTransport(connections: [connection])
        do {
            _ = try await socket(transport, timeoutSeconds: 1).respond(to: permissionRequest(), with: .choice("once"))
            XCTFail("expected a timeout")
        } catch {
            XCTAssertEqual(error.localizedDescription, "The answer may not have arrived. Check Slack.")
        }
        XCTAssertEqual(transport.connectCount, 1, "never retries once the answer frame was sent")
    }

    /// Brief item 5: a timeout must close the connection FIRST, because a real
    /// `URLSessionWebSocketTask.receive()` can ignore `Task` cancellation outright and simply never
    /// return — `NeverCancelsConnection.receive()` reproduces that (a synchronous `Thread.sleep`
    /// loop observes nothing from Swift concurrency's cooperative cancellation) so this proves the
    /// timeout still fires instead of hanging forever on `withThrowingTaskGroup`'s implicit await.
    func testTimeoutClosesTheConnectionFirstSoAReceiveThatIgnoresCancellationStillUnblocks() async throws {
        let connection = NeverCancelsConnection()
        let transport = FakeAnswerTransport(connections: [connection])
        do {
            _ = try await socket(transport, timeoutSeconds: 1).respond(to: permissionRequest(), with: .choice("once"))
            XCTFail("expected a timeout")
        } catch {
            XCTAssertEqual(error.localizedDescription, "The answer may not have arrived. Check Slack.")
        }
        XCTAssertTrue(connection.wasClosed, "the timeout path must close the connection, not just cancel its task")
    }

    func testTokenProviderNotSignedInGetsItsOwnSentenceNeverTheGenericOne() async throws {
        let failing = AnswerSocket(
            baseURL: URL(string: "https://dash.example.com")!,
            tokenProvider: { throw SessionControllerError.notSignedIn },
            transport: FakeAnswerTransport(connections: []), replyTimeoutSeconds: 1
        )
        do {
            _ = try await failing.respond(to: permissionRequest(), with: .choice("once"))
            XCTFail("expected notSignedIn")
        } catch {
            XCTAssertEqual(error.localizedDescription, "Sign in to Agent Huddle to send this answer.")
        }
    }

    func testConnectionDroppedBeforeSendingRetriesOnceThenSucceeds() async throws {
        let failing = FakeAnswerConnection(repliesByMethod: ["session.resume": .drop])
        let good = FakeAnswerConnection(repliesByMethod: ["session.resume": .ok, "approval.respond": .resolved])
        let transport = FakeAnswerTransport(connections: [failing, good])
        let receipt = try await socket(transport).respond(to: permissionRequest(), with: .choice("once"))
        XCTAssertEqual(receipt, .resolved)
        XCTAssertEqual(transport.connectCount, 2, "exactly one retry")
    }

    func testConnectionDroppedAfterSendingNeverRetries() async throws {
        let connection = FakeAnswerConnection(repliesByMethod: ["session.resume": .ok, "approval.respond": .drop])
        let transport = FakeAnswerTransport(connections: [connection])
        do {
            _ = try await socket(transport).respond(to: permissionRequest(), with: .choice("once"))
            XCTFail("expected an afterSend failure")
        } catch {
            XCTAssertEqual(error.localizedDescription, "The answer may not have arrived. Check Slack.")
        }
        XCTAssertEqual(transport.connectCount, 1, "never retries once the answer frame was sent")
    }

    func testEventsArrivingFirstAreSkippedNeverMistakenForTheReply() async throws {
        let connection = FakeAnswerConnection(
            leadingEvents: [
                ["jsonrpc": "2.0", "method": "event", "params": ["type": "gateway.ready"]],
                ["jsonrpc": "2.0", "method": "event", "params": ["type": "clarify.request"]],
            ],
            repliesByMethod: ["session.resume": .ok, "approval.respond": .resolved])
        let transport = FakeAnswerTransport(connections: [connection])
        let receipt = try await socket(transport).respond(to: permissionRequest(), with: .choice("once"))
        XCTAssertEqual(receipt, .resolved)
    }

    func testTwoAnswersAtTheSameTimeDoNotCrossWire() async throws {
        let connectionA = FakeAnswerConnection(repliesByMethod: ["session.resume": .ok, "approval.respond": .resolved])
        let connectionB = FakeAnswerConnection(repliesByMethod: ["session.resume": .ok, "approval.respond": .alreadyResolved])
        let transport = FakeAnswerTransport(connections: [connectionA, connectionB])
        let shared = socket(transport)
        async let first = shared.respond(to: permissionRequest(), with: .choice("once"))
        async let second = shared.respond(to: permissionRequest(), with: .choice("deny"))
        let (receiptA, receiptB) = try await (first, second)
        XCTAssertEqual(Set([receiptA, receiptB]), Set([AnswerReceipt.resolved, .alreadyResolved]))
    }
}
#endif
