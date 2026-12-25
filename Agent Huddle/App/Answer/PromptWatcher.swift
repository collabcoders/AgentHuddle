import Foundation

/// Watches the gateway for open prompts on the feed's Slack sessions over one `/api/ws` socket
/// (`docs/design/answer-path.md`). Lane `prompts` owns this file; lane `wire` calls it.
///
/// One connection for every watched session (brief item 1): after it accepts, this attaches to
/// each session with `session.resume {session_id, omit_messages: true}` (`AnswerFrames
/// .sessionResume` — never downloads the transcript), takes `prompts` from that reply, then
/// follows `approval.request`/`clarify.request`/`approval.settled`/`clarify.settled` events on the
/// SAME socket for as long as it stays open. A session dropped from the watched set is let go with
/// a plain `session.detach` and NEVER an `end_reason` (`AnswerFrames.sessionDetach`): an end reason
/// closes the session for every other viewer, including Slack's own relay, which this app must
/// never do. This file sends nothing else — no `submit`/`interrupt`/`steer`/`control`/device hello
/// (brief item 2): attaching only ever calls `AuthorityConnection.resume` ->
/// `SessionAuthority.attach` (`/opt/hermes/gateway/session_controls.py:977`,
/// `/opt/hermes/gateway/session_authority.py:452`), which joins this connection as a subscriber and
/// (for a LOCAL session only) can refresh that session's launch policy — nothing that touches a
/// Slack-started session's own turn, queue or execution state.
///
/// A refusal attaching to one session (an unknown id, a permission gap) never stops the others:
/// each attach is its own in-flight JSON-RPC call over the shared socket, awaited independently.
/// The reply may name a different session id than the one asked for (a compression continuation
/// resolves to its lineage root, `gateway/session_controls.py:924-945`) — this keeps every prompt
/// tagged with the id that was ASKED (`HuddleAgent.sessionId`, what the UI matches on), while
/// separately remembering the live id + `subscription_id` a later `session.detach` for that same
/// asked id must use (`gateway/session_controls.py:1042`: detach needs the exact subscription-map
/// key the resume that created it was filed under).
///
/// A dropped socket reconnects with growing pauses (2s, 4s, 8s, 16s, 32s, capped at 60s) and
/// re-attaches to everything still being watched; `onProblem` carries one plain sentence while
/// disconnected, `nil` again once re-attached (D12: nothing silent). `stop()` closes the socket and
/// drops everything; `PromptWatcher` does not reconnect after that.
@MainActor
final class PromptWatcher {
    /// Every open prompt, by session id (the ASKED id — `HuddleAgent.sessionId`). Called on each
    /// change, with the complete picture: a session no longer listed here was never attached, or
    /// has none open right now.
    var onChange: ([String: [HuddleRequest]]) -> Void = { _ in }
    /// One plain sentence when prompts cannot be read right now; nil once they can again (D12).
    var onProblem: (String?) -> Void = { _ in }

    private let baseURL: URL
    private let tokenProvider: @Sendable () async throws -> String
    private let transport: PromptTransport
    private let minReconnectDelaySeconds: UInt64
    private let maxReconnectDelaySeconds: UInt64
    private let resumeTimeoutSeconds: UInt64

    private var connection: PromptConnection?
    private var readLoopTask: Task<Void, Never>?
    private var reconnectTask: Task<Void, Never>?
    private var nextRpcId = 1
    /// Continuations for an in-flight RPC's reply, keyed by the id it was sent with; the read loop
    /// (the only thing that ever calls `connection.receive()`) fulfils them as replies arrive, so
    /// many attaches/detaches can be in flight on the one socket at once.
    private var pendingReplies: [Int: CheckedContinuation<[String: Any], Error>] = [:]
    /// The complete set `watch(sessionIds:)` was last told to watch — every id in here either has
    /// an `attachments` entry (resumed) or is still waiting for one (just added, or a refused/timed
    /// out attach that a future reconnect will retry).
    private var watchedSessionIds: Set<String> = []
    /// Asked session id -> what its `session.resume` reply actually said to use for `session
    /// .detach` later (`PromptRules.ResumeOutcome`), present only once that attach has succeeded.
    private var attachments: [String: PromptRules.ResumeOutcome] = [:]
    private var promptsByAskedSessionId: [String: [HuddleRequest]] = [:]
    private var reconnectDelaySeconds: UInt64
    /// Bumped by `stop()` and every reconnect attempt so a stale task (an old read loop, a timed-out
    /// attach, a superseded reconnect sleep) recognises it no longer speaks for the current
    /// connection and does nothing when it finally runs.
    private var generation = 0
    private var stopped = false

    init(
        baseURL: URL, tokenProvider: @escaping @Sendable () async throws -> String,
        transport: PromptTransport = URLSessionPromptTransport(),
        minReconnectDelaySeconds: UInt64 = 2, maxReconnectDelaySeconds: UInt64 = 60,
        resumeTimeoutSeconds: UInt64 = 10
    ) {
        self.baseURL = baseURL
        self.tokenProvider = tokenProvider
        self.transport = transport
        self.minReconnectDelaySeconds = minReconnectDelaySeconds
        self.maxReconnectDelaySeconds = maxReconnectDelaySeconds
        self.resumeTimeoutSeconds = resumeTimeoutSeconds
        self.reconnectDelaySeconds = minReconnectDelaySeconds
    }

    /// The complete set of sessions to watch; called after every feed, usually unchanged. Diffs
    /// against what was already watched: a newly-added id is attached (immediately if connected,
    /// or once the first connection comes up); a removed one is detached and its prompts dropped.
    func watch(sessionIds: Set<String>) {
        guard !stopped else { return }
        let added = sessionIds.subtracting(watchedSessionIds)
        let removed = watchedSessionIds.subtracting(sessionIds)
        watchedSessionIds = sessionIds
        var changed = false
        for askedId in removed {
            promptsByAskedSessionId.removeValue(forKey: askedId)
            changed = true
            if let outcome = attachments.removeValue(forKey: askedId) {
                detach(askedId: askedId, outcome: outcome)
            }
        }
        if changed { emitChange() }
        guard !added.isEmpty else { return }
        if let connection {
            let myGeneration = generation
            for askedId in added {
                Task { await self.resumeAndTrack(askedId: askedId, connection: connection, generation: myGeneration) }
            }
        } else {
            connect()
        }
    }

    /// Closes the socket and stops watching for good; never reconnects after this.
    func stop() {
        guard !stopped else { return }
        stopped = true
        generation += 1
        reconnectTask?.cancel()
        reconnectTask = nil
        readLoopTask?.cancel()
        readLoopTask = nil
        let closingConnection = connection
        connection = nil
        watchedSessionIds = []
        attachments.removeAll()
        promptsByAskedSessionId.removeAll()
        failAllPendingReplies(with: CancellationError())
        Task { await closingConnection?.close() }
    }

    // MARK: - Connect / reconnect

    private func connect() {
        guard !stopped, connection == nil, !watchedSessionIds.isEmpty else { return }
        let myGeneration = generation
        Task {
            do {
                let token = try await tokenProvider()
                let url = try Self.webSocketURL(baseURL: baseURL, token: token)
                let newConnection = try await transport.connect(to: url)
                guard myGeneration == self.generation, !self.stopped else { await newConnection.close(); return }
                self.connection = newConnection
                self.reconnectDelaySeconds = self.minReconnectDelaySeconds
                self.onProblem(nil)
                self.startReadLoop(newConnection, generation: myGeneration)
                for askedId in self.watchedSessionIds {
                    Task { await self.resumeAndTrack(askedId: askedId, connection: newConnection, generation: myGeneration) }
                }
            } catch {
                guard myGeneration == self.generation, !self.stopped else { return }
                self.onProblem(Self.problemMessage(for: error))
                self.scheduleReconnect()
            }
        }
    }

    private func startReadLoop(_ connection: PromptConnection, generation myGeneration: Int) {
        readLoopTask = Task {
            while !Task.isCancelled {
                do {
                    let frame = try await connection.receive()
                    guard myGeneration == self.generation else { return }
                    self.handle(frame: frame)
                } catch {
                    guard myGeneration == self.generation else { return }
                    self.handleDisconnect(error: error)
                    return
                }
            }
        }
    }

    private func handleDisconnect(error: Error) {
        guard !stopped else { return }
        connection = nil
        attachments.removeAll()  // the server drops every subscription the moment the socket closes
        failAllPendingReplies(with: error)
        if !promptsByAskedSessionId.isEmpty {
            promptsByAskedSessionId.removeAll()
            emitChange()
        }
        onProblem(Self.problemMessage(for: error))
        scheduleReconnect()
    }

    private func scheduleReconnect() {
        guard !stopped else { return }
        let delay = reconnectDelaySeconds
        reconnectDelaySeconds = min(reconnectDelaySeconds * 2, maxReconnectDelaySeconds)
        let myGeneration = generation
        reconnectTask = Task {
            try? await Task.sleep(nanoseconds: delay * 1_000_000_000)
            guard myGeneration == self.generation, !self.stopped else { return }
            self.connect()
        }
    }

    private func failAllPendingReplies(with error: Error) {
        let continuations = pendingReplies
        pendingReplies.removeAll()
        for (_, continuation) in continuations {
            continuation.resume(throwing: error)
        }
    }

    // MARK: - Attach / detach

    /// Sends `session.resume` for one newly-watched id and records the outcome. A refusal or
    /// timeout here is silent (no `onProblem`, no bubbled error) by design (brief item 1: "a
    /// refusal for one session must not stop the others") — that session simply has no prompts
    /// until the next `watch(sessionIds:)` call or reconnect tries again.
    private func resumeAndTrack(askedId: String, connection: PromptConnection, generation myGeneration: Int) async {
        let rpcId = allocateRpcId()
        do {
            try await connection.send(AnswerFrames.sessionResume(sessionId: askedId, rpcId: rpcId))
            let frame = try await awaitReply(rpcId, timeoutSeconds: resumeTimeoutSeconds)
            guard myGeneration == generation, !stopped, watchedSessionIds.contains(askedId) else { return }
            if frame["error"] != nil {
                return  // refused (not subscribed to anything else, not yet attached): leave it be
            }
            guard let result = frame["result"] as? [String: Any],
                  let outcome = PromptRules.resumeOutcome(
                      result: result, askedSessionId: askedId, receivedAt: Date().timeIntervalSince1970
                  ) else { return }
            attachments[askedId] = outcome
            promptsByAskedSessionId[askedId] = outcome.prompts
            emitChange()
        } catch {
            // Send failure or timeout: `connection`'s own read loop notices a dead socket on its
            // own and reconnects everything; nothing more to do for this one id here.
        }
    }

    /// Fire-and-forget: the brief needs this sent, not its reply read. Never carries `end_reason`
    /// (`AnswerFrames.sessionDetach`) — a plain viewer-leaving, never a close for other viewers.
    private func detach(askedId: String, outcome: PromptRules.ResumeOutcome) {
        guard let connection else { return }
        let rpcId = allocateRpcId()
        let frame = AnswerFrames.sessionDetach(sessionId: outcome.liveSessionId, subscriptionId: outcome.subscriptionId, rpcId: rpcId)
        Task { try? await connection.send(frame) }
    }

    // MARK: - Incoming frames

    private func handle(frame: [String: Any]) {
        if let id = frame["id"] as? Int, let continuation = pendingReplies.removeValue(forKey: id) {
            continuation.resume(returning: frame)
            return
        }
        guard frame["method"] as? String == "event", let params = frame["params"] as? [String: Any],
              let type = params["type"] as? String, let liveSessionId = params["session_id"] as? String,
              let askedId = askedSessionId(forLive: liveSessionId) else {
            return  // `gateway.ready`, or any event for a session this watcher never attached to
        }
        switch type {
        case "approval.request", "clarify.request":
            guard let payload = params["payload"] as? [String: Any],
                  let request = PromptRules.request(from: payload, sessionId: askedId, receivedAt: Date().timeIntervalSince1970)
            else { return }
            var prompts = promptsByAskedSessionId[askedId] ?? []
            prompts.removeAll { $0.id == request.id }  // a restored/duplicate publish never doubles up
            prompts.append(request)
            promptsByAskedSessionId[askedId] = prompts
            emitChange()
        case "approval.settled", "clarify.settled":
            guard let payload = params["payload"] as? [String: Any], let promptId = payload["prompt_id"] as? String,
                  var prompts = promptsByAskedSessionId[askedId], prompts.contains(where: { $0.id == promptId })
            else { return }
            prompts.removeAll { $0.id == promptId }
            promptsByAskedSessionId[askedId] = prompts
            emitChange()
        default:
            break  // nothing else is ever acted on
        }
    }

    /// The asked session id whose attach resolved to live session id `liveId` — reverses the
    /// compression mapping `resumeAndTrack` recorded, so an event tagged with the gateway's own
    /// resolved id still lands on the row that asked for it. (In the common uncompressed case
    /// `outcome.liveSessionId == askedId`, so this is also just a direct hit.)
    private func askedSessionId(forLive liveId: String) -> String? {
        attachments.first { $0.value.liveSessionId == liveId }?.key
    }

    private func emitChange() {
        onChange(promptsByAskedSessionId)
    }

    // MARK: - RPC plumbing

    private func allocateRpcId() -> Int {
        let id = nextRpcId
        nextRpcId += 1
        return id
    }

    /// Waits for the frame carrying `rpcId` (fulfilled by `handle(frame:)` on the shared read
    /// loop) or `timeoutSeconds`, whichever comes first — multiple calls can be in flight at once
    /// on the one socket.
    private func awaitReply(_ rpcId: Int, timeoutSeconds: UInt64) async throws -> [String: Any] {
        try await withThrowingTaskGroup(of: [String: Any].self) { group in
            group.addTask { @MainActor in
                try await withTaskCancellationHandler {
                    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<[String: Any], Error>) in
                        self.pendingReplies[rpcId] = continuation
                    }
                } onCancel: {
                    Task { @MainActor in
                        if let continuation = self.pendingReplies.removeValue(forKey: rpcId) {
                            continuation.resume(throwing: CancellationError())
                        }
                    }
                }
            }
            group.addTask {
                try await Task.sleep(nanoseconds: timeoutSeconds * 1_000_000_000)
                throw PromptReplyTimedOut()
            }
            defer { group.cancelAll() }
            guard let result = try await group.next() else { throw PromptReplyTimedOut() }
            return result
        }
    }

    /// `baseURL` (the saved dashboard URL, `http(s)://…`) rewritten to `ws(s)://…/api/ws?token=…`
    /// — identical rule to `AnswerSocket`'s own (kept local to each file: neither lane's socket
    /// depends on the other's).
    private static func webSocketURL(baseURL: URL, token: String) throws -> URL {
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            throw PromptWatcherError.couldNotConnect
        }
        switch components.scheme {
        case "https": components.scheme = "wss"
        case "http": components.scheme = "ws"
        default: break
        }
        var path = components.path
        if path.hasSuffix("/") { path.removeLast() }
        components.path = path + "/api/ws"
        components.queryItems = [URLQueryItem(name: "token", value: token)]
        guard let url = components.url else { throw PromptWatcherError.couldNotConnect }
        return url
    }

    /// One plain sentence for `onProblem` (D12: "a lost connection ... is a visible line"); never
    /// a raw Swift error description. `SessionControllerError.notSignedIn` (auth lane's frozen
    /// case) gets its own, same reasoning as `AnswerSocketError.beforeSend(.notSignedIn)`.
    private static func problemMessage(for error: Error) -> String {
        if case SessionControllerError.notSignedIn = error {
            return "Sign in to Agent Huddle to see open prompts."
        }
        return "Lost connection to Hermes. Retrying…"
    }
}

private struct PromptReplyTimedOut: Error {}

private enum PromptWatcherError: Error {
    case couldNotConnect
}

/// Minimal, type-erasing seam for `PromptWatcher`'s one long-lived socket — mirrors `App/Answer
/// /AnswerSocket.swift`'s `AnswerConnection`/`AnswerTransport` seam so a scripted fake needs no
/// networking or JSON encoding of its own, but kept as its own protocol (not shared) since the two
/// sockets have independent lifetimes and neither lane depends on the other's file.
protocol PromptConnection: Sendable {
    func send(_ frame: [String: Any]) async throws
    func receive() async throws -> [String: Any]
    func close() async
}

protocol PromptTransport: Sendable {
    func connect(to url: URL) async throws -> PromptConnection
}

/// `PromptTransport` over `URLSessionWebSocketTask` (prompts lane owns this file).
final class URLSessionPromptTransport: PromptTransport {
    func connect(to url: URL) async throws -> PromptConnection {
        let task = URLSession.shared.webSocketTask(with: url)
        // Same reasoning as `App/Answer/AnswerSocket.swift`'s `URLSessionAnswerTransport`: the
        // default 1 MB cap can refuse a wide `session.resume` reply (a busy session's open
        // prompts) outright.
        task.maximumMessageSize = 16 * 1024 * 1024
        task.resume()
        return URLSessionPromptConnection(task: task)
    }
}

private struct PromptWireDecodeFailed: Error {}

final class URLSessionPromptConnection: PromptConnection, @unchecked Sendable {
    private let task: URLSessionWebSocketTask

    init(task: URLSessionWebSocketTask) {
        self.task = task
    }

    func send(_ frame: [String: Any]) async throws {
        let data = try JSONSerialization.data(withJSONObject: frame)
        guard let text = String(data: data, encoding: .utf8) else { throw PromptWireDecodeFailed() }
        try await task.send(.string(text))
    }

    func receive() async throws -> [String: Any] {
        let message = try await task.receive()
        let text: String
        switch message {
        case .string(let value): text = value
        case .data(let value): text = String(decoding: value, as: UTF8.self)
        @unknown default: throw PromptWireDecodeFailed()
        }
        guard let data = text.data(using: .utf8),
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw PromptWireDecodeFailed()
        }
        return json
    }

    func close() async {
        task.cancel(with: .normalClosure, reason: nil)
    }
}
