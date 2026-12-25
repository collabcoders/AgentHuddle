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
/// `SessionAuthority.attach` (`/opt/hermes/gateway/session_controls.py:911`,
/// `/opt/hermes/gateway/session_authority.py:452` — traced in full in `docs/design
/// /answer-path.md`), which joins this connection as a subscriber and (for a LOCAL session only,
/// never a Slack one) can refresh that session's launch policy.
///
/// A refusal attaching to one session (an unknown id, a permission gap) never stops the others:
/// every resume is its own in-flight JSON-RPC call over the shared socket, matched by its own id —
/// never a continuation registered only after the frame is sent (round-3 item 2), and the reply is
/// applied SYNCHRONOUSLY inside the one read loop that received it (round-3 item 1), so an event
/// for the same session arriving on either side of that reply is never dropped: one arriving
/// before the attach resolves is buffered (bounded to while an attach is actually in flight) and
/// replayed, in order, after the snapshot (a settle still wins — it is replayed after the snapshot
/// applies); one arriving straight after is already matched, because `attachments` was updated in
/// the very same synchronous step that consumed the reply.
///
/// The reply may name a different session id than the one asked for (a compression continuation
/// resolves to its lineage root) — this keeps every prompt tagged with the id that was ASKED
/// (`HuddleAgent.sessionId`, what the UI matches on), while separately remembering the live id +
/// `subscription_id` a later `session.detach` for that same asked id must use (`gateway
/// /session_controls.py:1042`: detach needs the exact subscription-map key the resume that created
/// it was filed under).
///
/// A dropped socket reconnects with growing pauses (2s, 4s, 8s, 16s, 32s, capped at 60s — reset
/// only once the NEW connection has actually proven itself with a first received frame, round-3
/// item 6: `URLSessionWebSocketTask.resume()` returns before the handshake, so a "connect" against
/// a server that refuses would otherwise reset the backoff against nothing) and re-attaches to
/// everything still being watched; the last known prompts for each session are KEPT while
/// disconnected and REPLACED (not merged) once that session's fresh snapshot arrives (round-3 item
/// 7 — `onChange` never empties and refills for a short drop), except a session whose RE-attach is
/// refused, whose prompts are dropped (no longer trustworthy). An attach that fails (refusal or
/// timeout) is retried on a later `watch(sessionIds:)` call, with its own growing per-id pause
/// (30s up to 5 min, round-3 item 3) — never two attaches in flight for the same id at once.
/// `onProblem` carries one plain sentence while disconnected, OR while at least one watched
/// session cannot be attached even though the socket itself is up (round-3 item 4), `nil` once
/// everything is readable again (D12: nothing silent). `stop()` closes the socket and drops
/// everything; `PromptWatcher` does not reconnect after that.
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
    /// Round-3 item 3: how long an unattached id waits before its next retry, and the cap.
    private let minUnattachedRetrySeconds: UInt64
    private let maxUnattachedRetrySeconds: UInt64
    /// Round-3 item 8: native WebSocket protocol ping, never the JSON-RPC `gateway.ping` (that
    /// marks a client active for the gateway's scale-to-zero check, `tui_gateway/ws.py:30-48` —
    /// wrong signal to send just to notice a dead socket).
    private let pingIntervalSeconds: UInt64
    private let pingTimeoutSeconds: UInt64
    /// Round-3 item 12: how often the local deadline sweep runs (production default; tests call
    /// `expireOverdue(now:)` directly instead of waiting on this).
    private let expirySweepIntervalSeconds: UInt64
    private let clock: @Sendable () -> Double

    private var connection: PromptConnection?
    /// Round-3 item 5: sets while `connect()`'s own `Task` is between starting and either landing
    /// a connection or scheduling a reconnect pause — `watch` must not open a second socket while
    /// this is true, or while `reconnectTask` is already waiting out a pause.
    private var isConnecting = false
    private var readLoopTask: Task<Void, Never>?
    private var pingTask: Task<Void, Never>?
    private var expirySweepTask: Task<Void, Never>?
    private var reconnectTask: Task<Void, Never>?
    private var nextRpcId = 1
    /// rpc id -> the ASKED session id, for a `session.resume` sent and not yet answered. Entered
    /// BEFORE the frame is sent (round-3 item 2: a reply racing ahead of a continuation that
    /// registers only after `send` returns is the bug an earlier round shipped). `session.detach`
    /// is fire-and-forget and never tracked here.
    private var pendingResumeRpcIds: [Int: String] = [:]
    /// The complete set `watch(sessionIds:)` was last told to watch.
    private var watchedSessionIds: Set<String> = []
    /// Asked session id -> what its `session.resume` reply actually said to use for `session
    /// .detach` later (`PromptRules.ResumeOutcome`), present only once that attach has succeeded.
    private var attachments: [String: PromptRules.ResumeOutcome] = [:]
    private var promptsByAskedSessionId: [String: [HuddleRequest]] = [:]
    /// prompt id -> `deadline_at` (round-3 item 12), for whichever currently-held prompts carry
    /// one; swept by `expireOverdue(now:)`.
    private var deadlines: [String: Double] = [:]
    /// Round-3 item 1: prompt events whose live session id matches no CURRENT attachment, kept
    /// only while at least one attach is genuinely in flight (`pendingResumeRpcIds` non-empty) —
    /// the attach that resolves to this same live id replays them, in order, after its snapshot;
    /// cleared whenever no attach is left pending, so an event for a truly unknown session never
    /// grows this forever.
    private var bufferedEventsByLiveId: [String: [[String: Any]]] = [:]
    /// Round-3 item 3: asked id -> its next doubling retry delay, and the epoch second it may be
    /// retried again. Both cleared the moment that id attaches successfully.
    private var unattachedRetryDelaySeconds: [String: UInt64] = [:]
    private var unattachedNotBefore: [String: Double] = [:]
    private var reconnectDelaySeconds: UInt64
    /// The error behind the current disconnect, for `onProblem`'s message — nil once connected
    /// (cleared on the first received frame, matching the backoff reset, round-3 item 6).
    private var lastConnectFailure: Error?
    private var lastProblemMessage: String?
    /// Bumped by `stop()` and every reconnect attempt so a stale task (an old read loop, a timed-
    /// out attach, a superseded reconnect sleep) recognises it no longer speaks for the current
    /// connection and does nothing when it finally runs.
    private var generation = 0
    private var stopped = false

    init(
        baseURL: URL, tokenProvider: @escaping @Sendable () async throws -> String,
        transport: PromptTransport = URLSessionPromptTransport(),
        minReconnectDelaySeconds: UInt64 = 2, maxReconnectDelaySeconds: UInt64 = 60,
        resumeTimeoutSeconds: UInt64 = 10,
        minUnattachedRetrySeconds: UInt64 = 30, maxUnattachedRetrySeconds: UInt64 = 300,
        pingIntervalSeconds: UInt64 = 25, pingTimeoutSeconds: UInt64 = 10,
        expirySweepIntervalSeconds: UInt64 = 5, clock: @escaping @Sendable () -> Double = { Date().timeIntervalSince1970 }
    ) {
        self.baseURL = baseURL
        self.tokenProvider = tokenProvider
        self.transport = transport
        self.minReconnectDelaySeconds = minReconnectDelaySeconds
        self.maxReconnectDelaySeconds = maxReconnectDelaySeconds
        self.resumeTimeoutSeconds = resumeTimeoutSeconds
        self.minUnattachedRetrySeconds = minUnattachedRetrySeconds
        self.maxUnattachedRetrySeconds = maxUnattachedRetrySeconds
        self.pingIntervalSeconds = pingIntervalSeconds
        self.pingTimeoutSeconds = pingTimeoutSeconds
        self.expirySweepIntervalSeconds = expirySweepIntervalSeconds
        self.clock = clock
        self.reconnectDelaySeconds = minReconnectDelaySeconds
    }

    /// The complete set of sessions to watch; called after every feed, usually unchanged. Diffs
    /// against what was already watched: a newly-added id is attached (immediately if connected,
    /// or once the first connection comes up); a removed one is detached and its prompts dropped.
    /// Also retries every STILL-watched id whose last attach failed and whose own backoff has
    /// elapsed (round-3 item 3) — this is the only thing that drives that retry, by design: no
    /// separate internal timer, since `wire` calls this on every feed poll regardless of a diff.
    func watch(sessionIds: Set<String>) {
        guard !stopped else { return }
        startExpirySweepLoopIfNeeded()  // round-4 item 4: from the first watch, independent of the socket
        let removed = watchedSessionIds.subtracting(sessionIds)
        watchedSessionIds = sessionIds
        var changed = false
        for askedId in removed {
            if promptsByAskedSessionId.removeValue(forKey: askedId) != nil { changed = true }
            clearDeadlines(for: askedId)
            unattachedRetryDelaySeconds.removeValue(forKey: askedId)
            unattachedNotBefore.removeValue(forKey: askedId)
            if let outcome = attachments.removeValue(forKey: askedId) {
                sendDetach(askedId: askedId, outcome: outcome)
            }
            // Round-4 item 5: an id whose `session.resume` is still in flight (no `attachments`
            // entry yet) is left in `pendingResumeRpcIds` on purpose — `handleResumeReply` itself
            // sends the detach once that reply actually names a subscription, so a subscription
            // the gateway only just granted is never left dangling.
        }
        if changed { emitChange() }
        guard !sessionIds.isEmpty else {
            recomputeProblem()
            return
        }
        if let connection {
            let myGeneration = generation
            for askedId in sessionIds {
                attemptResumeIfEligible(askedId, connection: connection, generation: myGeneration)
            }
        } else if !isConnecting && reconnectTask == nil {
            connect()  // round-3 item 5: never a second socket
        }
        // Round-4 item 3: AFTER the attach attempts above, not before — a brand-new id has no
        // entry in `unattachedNotBefore` (nothing has failed for it yet) and the stranded count
        // only reads THAT set, so this was never strictly necessary for correctness, but a stray
        // read mid-attach (before `pendingResumeRpcIds` even gets its entry) is exactly the kind
        // of ordering bug this also guards against structurally, not just via the tighter formula.
        recomputeProblem()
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
        pingTask?.cancel()
        pingTask = nil
        expirySweepTask?.cancel()
        expirySweepTask = nil
        let closingConnection = connection
        connection = nil
        isConnecting = false
        watchedSessionIds = []
        attachments.removeAll()
        promptsByAskedSessionId.removeAll()
        deadlines.removeAll()
        bufferedEventsByLiveId.removeAll()
        pendingResumeRpcIds.removeAll()
        unattachedRetryDelaySeconds.removeAll()
        unattachedNotBefore.removeAll()
        Task { await closingConnection?.close() }
    }

    // MARK: - Connect / reconnect

    private func connect() {
        guard !stopped, connection == nil, !isConnecting, !watchedSessionIds.isEmpty else { return }
        isConnecting = true
        let myGeneration = generation
        Task {
            do {
                let token = try await self.tokenProvider()
                let url = try Self.webSocketURL(baseURL: self.baseURL, token: token)
                let newConnection = try await self.transport.connect(to: url)
                guard myGeneration == self.generation, !self.stopped else { await newConnection.close(); return }
                self.isConnecting = false
                self.connection = newConnection
                // Round-3 item 6: backoff/`onProblem` reset only on the first received frame, NOT
                // here — `resume()` returning is not proof the handshake with a real server (as
                // opposed to one that is about to refuse it) ever completed.
                // Round-4 item 4: catch up immediately, rather than waiting for the next periodic
                // tick — a prompt that crossed its `deadline_at` while this socket was down (the
                // sweep itself keeps running the whole time, see `watch`) deserves to disappear
                // the moment we're back, not up to `expirySweepIntervalSeconds` later.
                self.expireOverdue(now: self.clock())
                self.startReadLoop(newConnection, generation: myGeneration)
                self.startPingLoop(newConnection, generation: myGeneration)
                for askedId in self.watchedSessionIds {
                    self.attemptResumeIfEligible(askedId, connection: newConnection, generation: myGeneration)
                }
            } catch {
                guard myGeneration == self.generation, !self.stopped else { return }
                self.isConnecting = false
                self.lastConnectFailure = error
                self.recomputeProblem()
                self.scheduleReconnect()
            }
        }
    }

    private func startReadLoop(_ connection: PromptConnection, generation myGeneration: Int) {
        readLoopTask = Task {
            var receivedFirstFrame = false
            while !Task.isCancelled {
                do {
                    let frame = try await connection.receive()
                    guard myGeneration == self.generation else { return }
                    if !receivedFirstFrame {
                        receivedFirstFrame = true
                        self.reconnectDelaySeconds = self.minReconnectDelaySeconds
                        self.lastConnectFailure = nil
                        self.recomputeProblem()
                    }
                    self.handle(frame: frame)
                } catch is PromptFrameDecodeFailed {
                    continue  // round-3 item 9: one bad frame is skipped, never ends the connection
                } catch {
                    guard myGeneration == self.generation else { return }
                    self.handleDisconnect(error: error)
                    return
                }
            }
        }
    }

    private func startPingLoop(_ connection: PromptConnection, generation myGeneration: Int) {
        pingTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: self.pingIntervalSeconds * 1_000_000_000)
                guard !Task.isCancelled, myGeneration == self.generation, !self.stopped else { return }
                do {
                    try await Self.pingWithTimeout(connection, timeoutSeconds: self.pingTimeoutSeconds)
                } catch {
                    guard !Task.isCancelled, myGeneration == self.generation, !self.stopped else { return }
                    self.handleDisconnect(error: error)
                    return
                }
            }
        }
    }

    /// Round-3 item 8: no pong within `timeoutSeconds` counts as a drop. Closes the connection
    /// FIRST on timeout, same reasoning as `AnswerSocket.awaitReply`: a native ping's completion
    /// handler can likewise outlive `Task` cancellation alone.
    private static func pingWithTimeout(_ connection: PromptConnection, timeoutSeconds: UInt64) async throws {
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask { try await connection.ping() }
            group.addTask {
                try await Task.sleep(nanoseconds: timeoutSeconds * 1_000_000_000)
                await connection.close()
                throw PromptPingTimedOut()
            }
            defer { group.cancelAll() }
            try await group.next()
        }
    }

    /// Round-4 item 4: independent of the connection — started once, from the first `watch`
    /// call, and only ever stopped by `stop()`. Previously tied to each connection's lifetime
    /// (started in `connect()`, cancelled in `handleDisconnect`), so a long drop meant an expired
    /// request kept its Allow button until the NEXT successful reconnect.
    private func startExpirySweepLoopIfNeeded() {
        guard expirySweepTask == nil, !stopped else { return }
        expirySweepTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: self.expirySweepIntervalSeconds * 1_000_000_000)
                guard !Task.isCancelled, !self.stopped else { return }
                self.expireOverdue(now: self.clock())
            }
        }
    }

    private func handleDisconnect(error: Error) {
        guard !stopped else { return }
        // Round-4 item 1: raised BEFORE anything else is scheduled or cancelled. Without this, a
        // ping/read-loop task that was merely `.cancel()`-ed (never actually stopped mid-sleep —
        // `try? await Task.sleep` swallows `CancellationError` silently) would still pass its OWN
        // generation check below, notice the now-dead connection on its next step, and call this
        // function a SECOND time for the exact same drop: the backoff would double twice and a
        // second reconnect timer would replace the first one without ever cancelling it.
        generation += 1
        let dyingConnection = connection
        connection = nil
        isConnecting = false
        readLoopTask?.cancel(); readLoopTask = nil
        pingTask?.cancel(); pingTask = nil
        // The server drops every subscription the instant the physical socket closes; nothing
        // left to detach. Round-3 item 7: prompts themselves are KEPT (not cleared) so `onChange`
        // doesn't empty and refill for a short drop — only replaced per-session once that
        // session's fresh snapshot lands on re-attach. Round-4 item 4: the expiry sweep is NOT
        // touched here any more — it runs independent of the connection (see `watch`/`stop`).
        attachments.removeAll()
        pendingResumeRpcIds.removeAll()
        bufferedEventsByLiveId.removeAll()
        lastConnectFailure = error
        recomputeProblem()
        scheduleReconnect()
        Task { await dyingConnection?.close() }  // round-3 item 9: close the old socket, every time
    }

    private func scheduleReconnect() {
        guard !stopped else { return }
        reconnectTask?.cancel()  // round-4 item 1: never let a second timer replace the first unmanaged
        let delay = reconnectDelaySeconds
        reconnectDelaySeconds = min(reconnectDelaySeconds * 2, maxReconnectDelaySeconds)
        let myGeneration = generation
        reconnectTask = Task {
            try? await Task.sleep(nanoseconds: delay * 1_000_000_000)
            guard !Task.isCancelled, myGeneration == self.generation, !self.stopped else { return }
            self.reconnectTask = nil
            self.connect()
        }
    }

    // MARK: - Attach / detach

    /// Sends `session.resume` for `askedId` unless it is already attached or already has an
    /// attempt in flight (round-3 item 3: "never two attaches in flight for one id"), and unless
    /// its own backoff after a previous failure hasn't elapsed yet.
    private func attemptResumeIfEligible(_ askedId: String, connection: PromptConnection, generation myGeneration: Int) {
        guard attachments[askedId] == nil, !pendingResumeRpcIds.values.contains(askedId) else { return }
        if let notBefore = unattachedNotBefore[askedId], clock() < notBefore { return }
        let rpcId = allocateRpcId()
        pendingResumeRpcIds[rpcId] = askedId  // registered BEFORE send (round-3 item 2)
        Task {
            do {
                try await connection.send(AnswerFrames.sessionResume(sessionId: askedId, rpcId: rpcId))
            } catch {
                guard myGeneration == self.generation, !self.stopped else { return }
                guard self.pendingResumeRpcIds.removeValue(forKey: rpcId) != nil else { return }
                // Round-4 item 2: a failed SEND means the socket itself is broken (the frame never
                // reached the server) — treat it exactly like any other dropped connection, never
                // as a refusal of this one session (which would wrongly drop its prompts and block
                // a retry for 30s even once a brand-new, healthy connection comes up).
                self.handleDisconnect(error: error)
            }
        }
        // A reply that never comes (refused silently, or a dead peer the ping loop hasn't
        // noticed yet): resolved by the SAME shared dictionary `handle(frame:)` consumes, so
        // whichever of this timeout or a real reply runs first wins; the other is a no-op.
        Task {
            try? await Task.sleep(nanoseconds: self.resumeTimeoutSeconds * 1_000_000_000)
            guard !Task.isCancelled, myGeneration == self.generation, !self.stopped else { return }
            guard self.pendingResumeRpcIds.removeValue(forKey: rpcId) != nil else { return }
            // Round-4 item 2: a TIMEOUT is not a refusal — the gateway may still answer it, or may
            // never have seen it at all; only an actual error reply means the session's prompts
            // are no longer trustworthy. Keep them, only set the retry pause.
            self.markAttachTimedOut(askedId)
            if self.pendingResumeRpcIds.isEmpty { self.bufferedEventsByLiveId.removeAll() }
        }
    }

    /// Round-3 item 3: a failed attach's own growing retry pause (30s, 60s, ... capped at 5 min),
    /// reset the moment that id next attaches successfully.
    private func scheduleUnattachedRetry(for askedId: String) {
        let delay = unattachedRetryDelaySeconds[askedId] ?? minUnattachedRetrySeconds
        unattachedRetryDelaySeconds[askedId] = min(delay * 2, maxUnattachedRetrySeconds)
        unattachedNotBefore[askedId] = clock() + Double(delay)
    }

    /// Round-4 item 2: only a REAL error reply (a definite refusal, or a reply too malformed to
    /// trust) means a RE-attach's prompts are no longer trustworthy — drops them (round-3 item 7).
    private func markAttachRefused(_ askedId: String) {
        guard watchedSessionIds.contains(askedId) else { return }  // dropped meanwhile: nothing to retry
        scheduleUnattachedRetry(for: askedId)
        if promptsByAskedSessionId.removeValue(forKey: askedId) != nil {
            clearDeadlines(for: askedId)
            emitChange()
        }
        recomputeProblem()
    }

    /// Round-4 item 2: a TIMEOUT only sets the retry pause — the prompts this session already
    /// held (kept across a drop, round-3 item 7) are left exactly alone.
    private func markAttachTimedOut(_ askedId: String) {
        guard watchedSessionIds.contains(askedId) else { return }  // dropped meanwhile: nothing to retry
        scheduleUnattachedRetry(for: askedId)
        recomputeProblem()
    }

    /// Fire-and-forget: the brief needs this sent, not its reply read. Never carries `end_reason`
    /// (`AnswerFrames.sessionDetach`) — a plain viewer-leaving, never a close for other viewers.
    private func sendDetach(askedId: String, outcome: PromptRules.ResumeOutcome) {
        guard let connection else { return }
        let rpcId = allocateRpcId()
        let frame = AnswerFrames.sessionDetach(sessionId: outcome.liveSessionId, subscriptionId: outcome.subscriptionId, rpcId: rpcId)
        Task { try? await connection.send(frame) }
    }

    // MARK: - Incoming frames

    private func handle(frame: [String: Any]) {
        if let id = frame["id"] as? Int, let askedId = pendingResumeRpcIds.removeValue(forKey: id) {
            handleResumeReply(askedId: askedId, frame: frame)
            return
        }
        guard frame["method"] as? String == "event", let params = frame["params"] as? [String: Any],
              let type = params["type"] as? String, let liveSessionId = params["session_id"] as? String else {
            return  // `gateway.ready`, or a reply this watcher isn't tracking (a detach's own)
        }
        if type == "session.replay_gap" {
            handleReplayGap(liveSessionId: liveSessionId)
            return
        }
        guard let askedId = askedSessionId(forLive: liveSessionId) else {
            // Round-3 item 1: unknown NOW, but an attach that could still resolve to this live id
            // is in flight — buffer it rather than drop it for good. Bounded: only while
            // something is pending, and cleared the moment nothing is (in `handleResumeReply`'s
            // fallback and the resume-timeout path above).
            if !pendingResumeRpcIds.isEmpty {
                bufferedEventsByLiveId[liveSessionId, default: []].append(frame)
            }
            return
        }
        applyEvent(type: type, askedId: askedId, params: params)
    }

    private func handleResumeReply(askedId: String, frame: [String: Any]) {
        guard frame["error"] == nil else {
            if watchedSessionIds.contains(askedId) { markAttachRefused(askedId) }
            if pendingResumeRpcIds.isEmpty { bufferedEventsByLiveId.removeAll() }
            return
        }
        guard let result = frame["result"] as? [String: Any],
              let outcome = PromptRules.resumeOutcome(result: result, askedSessionId: askedId, receivedAt: clock())
        else {
            if watchedSessionIds.contains(askedId) { markAttachRefused(askedId) }
            if pendingResumeRpcIds.isEmpty { bufferedEventsByLiveId.removeAll() }
            return
        }
        guard watchedSessionIds.contains(askedId) else {
            // Round-4 item 5: this id left the watched set while its OWN resume was still in
            // flight — the gateway now thinks this connection subscribed to it. Give that
            // subscription straight back rather than leaving it dangling until the whole socket
            // eventually disconnects (the only other path that would ever release it).
            sendDetach(askedId: askedId, outcome: outcome)
            if pendingResumeRpcIds.isEmpty { bufferedEventsByLiveId.removeAll() }
            return
        }
        attachments[askedId] = outcome
        unattachedRetryDelaySeconds.removeValue(forKey: askedId)
        unattachedNotBefore.removeValue(forKey: askedId)
        // The fresh snapshot REPLACES whatever this session held (round-3 item 7), oldest first.
        clearDeadlines(for: askedId)
        promptsByAskedSessionId[askedId] = outcome.prompts
        for (promptId, deadlineAt) in outcome.deadlines { deadlines[promptId] = deadlineAt }
        // Round-3 item 1: a settle must win over the snapshot — replay, in order, whatever
        // arrived for this live id while the attach was in flight, on TOP of the snapshot just
        // applied (an event for a prompt the snapshot also listed removes it; one for a prompt
        // the snapshot doesn't list yet adds it).
        if let buffered = bufferedEventsByLiveId.removeValue(forKey: outcome.liveSessionId) {
            for bufferedFrame in buffered {
                guard let params = bufferedFrame["params"] as? [String: Any],
                      let type = params["type"] as? String else { continue }
                applyEvent(type: type, askedId: askedId, params: params, suppressChangeNotification: true)
            }
        }
        if pendingResumeRpcIds.isEmpty { bufferedEventsByLiveId.removeAll() }  // bound: never kept past this
        recomputeProblem()
        emitChange()
    }

    /// Round-3 item 10: `session.replay_gap` means the gateway ended this subscription outright
    /// (`session_events.py`'s `overflow` path, `publish`'s own `self.fanout.write(..., overflow:)`
    /// — a peer whose event subscription fell behind gets this instead of the frame it missed).
    /// Re-attach right away: this is a renewal, not a failure, so it skips the normal backoff.
    private func handleReplayGap(liveSessionId: String) {
        guard let askedId = askedSessionId(forLive: liveSessionId) else { return }
        attachments.removeValue(forKey: askedId)
        unattachedNotBefore.removeValue(forKey: askedId)
        unattachedRetryDelaySeconds.removeValue(forKey: askedId)
        recomputeProblem()
        if let connection, watchedSessionIds.contains(askedId) {
            attemptResumeIfEligible(askedId, connection: connection, generation: generation)
        }
    }

    private func applyEvent(type: String, askedId: String, params: [String: Any], suppressChangeNotification: Bool = false) {
        switch type {
        case "approval.request", "clarify.request":
            guard let payload = params["payload"] as? [String: Any],
                  let request = PromptRules.request(from: payload, sessionId: askedId, receivedAt: clock())
            else { return }
            var prompts = promptsByAskedSessionId[askedId] ?? []
            prompts.removeAll { $0.id == request.id }  // a restored/duplicate publish never doubles up
            prompts.append(request)
            promptsByAskedSessionId[askedId] = prompts
            if let deadlineAt = PromptRules.deadline(from: payload) { deadlines[request.id] = deadlineAt }
            if !suppressChangeNotification { emitChange() }
        case "approval.settled", "clarify.settled":
            guard let payload = params["payload"] as? [String: Any], let promptId = payload["prompt_id"] as? String
            else { return }
            deadlines.removeValue(forKey: promptId)
            guard var prompts = promptsByAskedSessionId[askedId], prompts.contains(where: { $0.id == promptId })
            else { return }
            prompts.removeAll { $0.id == promptId }
            promptsByAskedSessionId[askedId] = prompts
            if !suppressChangeNotification { emitChange() }
        default:
            break  // nothing else is ever acted on
        }
    }

    /// The asked session id whose attach resolved to live session id `liveId` — reverses the
    /// compression mapping `handleResumeReply` recorded, so an event tagged with the gateway's own
    /// resolved id still lands on the row that asked for it. (In the common uncompressed case
    /// `outcome.liveSessionId == askedId`, so this is also just a direct hit.)
    private func askedSessionId(forLive liveId: String) -> String? {
        attachments.first { $0.value.liveSessionId == liveId }?.key
    }

    // MARK: - Expiry (round-3 item 12)

    /// Removes any currently-held prompt whose own `deadline_at` is at or before `now`, and calls
    /// `onChange` once if anything changed. Internal (not `private`) so `PromptWatcherTests` can
    /// drive it with a controlled `now` instead of racing a real sleep — the production path
    /// calls this from `startExpirySweepLoop` every `expirySweepIntervalSeconds`.
    func expireOverdue(now: Double) {
        let overdueIds = deadlines.filter { $0.value <= now }.keys
        guard !overdueIds.isEmpty else { return }
        var changed = false
        for promptId in overdueIds {
            deadlines.removeValue(forKey: promptId)
            for (askedId, prompts) in promptsByAskedSessionId where prompts.contains(where: { $0.id == promptId }) {
                promptsByAskedSessionId[askedId] = prompts.filter { $0.id != promptId }
                changed = true
            }
        }
        if changed { emitChange() }
    }

    private func clearDeadlines(for askedId: String) {
        for request in promptsByAskedSessionId[askedId] ?? [] {
            deadlines.removeValue(forKey: request.id)
        }
    }

    private func emitChange() {
        onChange(promptsByAskedSessionId)
    }

    // MARK: - onProblem (D12 — round-3 item 4)

    /// Recomputes the one sentence `onProblem` should be showing right now and calls it only when
    /// the message actually changed, so a merely-unchanged recheck (every `watch` call) is silent.
    private func recomputeProblem() {
        let message: String?
        if connection == nil {
            // nil while a first-ever connect attempt simply hasn't resolved yet (nothing has
            // actually failed): only `connect()`'s catch or `handleDisconnect` ever set
            // `lastConnectFailure`, and either already called this themselves.
            message = lastConnectFailure.map { Self.problemMessage(for: $0) }
        } else {
            // Round-4 item 3: only ids with a REAL recorded failure (an entry in
            // `unattachedNotBefore`, set only by `markAttachRefused`/`markAttachTimedOut` after an
            // attempt actually failed) count as stranded — a brand-new id that simply hasn't had
            // its first attach attempt answered yet is "in progress", not "stranded", and must
            // never flash this line.
            let strandedCount = watchedSessionIds.intersection(unattachedNotBefore.keys).subtracting(attachments.keys).count
            message = strandedCount > 0 ? Self.strandedMessage(count: strandedCount) : nil
        }
        guard message != lastProblemMessage else { return }
        lastProblemMessage = message
        onProblem(message)
    }

    /// Round-3 item 4: "Can't read requests for 2 agents. Answer those in Slack." — one sentence
    /// while at least one watched session has no working attach (a definite refusal, or an attach
    /// that timed out and hasn't been retried yet), never silent (D12).
    private static func strandedMessage(count: Int) -> String {
        let noun = count == 1 ? "agent" : "agents"
        return "Can't read requests for \(count) \(noun). Answer those in Slack."
    }

    // MARK: - RPC plumbing

    private func allocateRpcId() -> Int {
        let id = nextRpcId
        nextRpcId += 1
        return id
    }

    /// `baseURL` (the saved dashboard URL, `http(s)://…`) rewritten to `ws(s)://…/api/ws?token=…`
    /// — identical rule to `AnswerSocket`'s own (kept local to each file: neither lane's socket
    /// depends on the other's). Round-3 item 13: `URLComponents.queryItems` leaves a literal `+`
    /// un-escaped (valid in a bare query per RFC 3986), but the server decodes the query with
    /// form-urlencoded conventions where `+` means a space (`urllib.parse.parse_qsl`'s default,
    /// what `/opt/hermes/hermes_cli/web_server_chat.py`'s request-query reading goes through) — an
    /// un-escaped `+` in a base64 token (whose alphabet includes it) silently corrupts the token.
    /// `percentEncodedQuery` bypasses `URLComponents`'s own query-item encoder so `+` gets escaped
    /// too, not just the characters it considers unsafe.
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
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "+")
        let encodedToken = token.addingPercentEncoding(withAllowedCharacters: allowed) ?? token
        components.percentEncodedQuery = "token=" + encodedToken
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

private struct PromptPingTimedOut: Error {}

private enum PromptWatcherError: Error {
    case couldNotConnect
}

/// Minimal, type-erasing seam for `PromptWatcher`'s one long-lived socket — mirrors `App/Answer
/// /AnswerSocket.swift`'s `AnswerConnection`/`AnswerTransport` seam so a scripted fake needs no
/// networking or JSON encoding of its own, but kept as its own protocol (not shared) since the two
/// sockets have independent lifetimes and neither lane depends on the other's file.
protocol PromptConnection: Sendable {
    func send(_ frame: [String: Any]) async throws
    /// One decoded JSON frame; throws `PromptFrameDecodeFailed` for exactly one undecodable
    /// message (round-3 item 9 — the read loop skips it and keeps reading), or any OTHER error
    /// when the socket itself is dead (ends the connection).
    func receive() async throws -> [String: Any]
    /// A native WebSocket protocol ping (round-3 item 8) — never a JSON-RPC frame. Returns once
    /// the pong arrives; throws if the connection fails first. No inherent timeout of its own
    /// (`PromptWatcher.pingWithTimeout` supplies one).
    func ping() async throws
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

/// One frame this app could not decode as JSON (round-3 item 9) — distinct from every other
/// `receive()` failure, which means the connection itself is dead.
struct PromptFrameDecodeFailed: Error {}

/// Wraps a completion-handler-based API, guarding against the handler firing more than once
/// (round-4 item 6: `URLSessionWebSocketTask.sendPing`'s handler can do exactly this when the
/// socket dies mid-ping) — every call after the first is silently dropped, never resumed again.
/// Not `private`/file-scoped-only: `PromptWatcherTests` exercises the guard directly with a fake
/// `register` closure, since a real `URLSessionWebSocketTask` can't be made to double-invoke its
/// handler on demand from a unit test.
func firstCallOnlyContinuation<T>(
    _ register: (@escaping (Result<T, Error>) -> Void) -> Void
) async throws -> T {
    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<T, Error>) in
        let lock = NSLock()
        var didResume = false
        register { result in
            lock.lock()
            let isFirstCall = !didResume
            didResume = true
            lock.unlock()
            guard isFirstCall else { return }
            continuation.resume(with: result)
        }
    }
}

final class URLSessionPromptConnection: PromptConnection, @unchecked Sendable {
    private let task: URLSessionWebSocketTask

    init(task: URLSessionWebSocketTask) {
        self.task = task
    }

    func send(_ frame: [String: Any]) async throws {
        let data = try JSONSerialization.data(withJSONObject: frame)
        guard let text = String(data: data, encoding: .utf8) else { throw PromptFrameDecodeFailed() }
        try await task.send(.string(text))
    }

    func receive() async throws -> [String: Any] {
        let message = try await task.receive()  // a real transport error propagates untouched
        let text: String
        switch message {
        case .string(let value): text = value
        case .data(let value): text = String(decoding: value, as: UTF8.self)
        @unknown default: throw PromptFrameDecodeFailed()
        }
        guard let data = text.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw PromptFrameDecodeFailed()
        }
        return json
    }

    /// Round-4 item 6: `URLSessionWebSocketTask.sendPing`'s completion handler can fire MORE than
    /// once when the socket dies mid-ping (an Apple API quirk) — a second `resume` of a
    /// `CheckedContinuation` is a fatal error, crashing the app. `firstCallOnlyContinuation`
    /// guards every call this file makes through a completion handler the same way.
    func ping() async throws {
        try await firstCallOnlyContinuation { (completion: @escaping (Result<Void, Error>) -> Void) in
            task.sendPing { error in
                if let error {
                    completion(.failure(error))
                } else {
                    completion(.success(()))
                }
            }
        }
    }

    func close() async {
        task.cancel(with: .normalClosure, reason: nil)
    }
}
