import Foundation

/// Plain-sentence errors `respond(to:with:)` can throw (`LocalizedError`, never a raw Swift case
/// name or a token/ticket — AGENTS.md: "Errors the user sees are plain sentences, never a Swift
/// enum name"). `retryableBeforeSend` is the only thing `respond` inspects to decide on its one
/// retry; everything else is display text.
enum AnswerSocketError: LocalizedError, Equatable {
    /// The no-arg stub `init()` (kept compiling for pre-merge call sites, swarm contract
    /// 2026-12-25 14:48:14) — nothing is ever sent, so it must fail rather than show "Allowed ✓"
    /// for an answer the gateway never received.
    case notImplemented
    /// Anything that failed before the answer frame was handed to the socket: connecting,
    /// authenticating, or the `session.resume` handshake (including an explicit refusal of it).
    /// `respond(to:with:)` retries the whole attempt once for any of these.
    case beforeSend(BeforeSendReason)
    /// The answer frame was handed to the socket, and then the reply never came (timeout) or the
    /// connection dropped before it arrived — genuinely unknown whether the gateway saw it. Never
    /// retried: a retry could double-answer a prompt the first attempt actually resolved.
    case afterSend
    /// The answer frame was sent AND the gateway replied — with a refusal. Not ambiguous (the
    /// server definitely saw and rejected it), so the real reason is shown instead of the
    /// afterSend message.
    case refusedAfterSend(String)

    enum BeforeSendReason: Equatable {
        case couldNotConnect
        /// `tokenProvider()` threw `SessionControllerError.notSignedIn` (auth lane's file): a
        /// distinct, clearer sentence than the generic "couldn't reach Hermes" — the owner isn't
        /// signed in, nothing a retry alone will fix.
        case notSignedIn
        case refused(String)
    }

    var retryableBeforeSend: Bool {
        if case .beforeSend = self { return true }
        return false
    }

    var errorDescription: String? {
        switch self {
        case .notImplemented:
            return "Answering is not available yet"
        case .beforeSend(.couldNotConnect):
            return "Couldn't reach Hermes to send the answer. Try again."
        case .beforeSend(.notSignedIn):
            return "Sign in to Agent Huddle to send this answer."
        case .beforeSend(.refused(let reason)):
            return Self.sentence(forRefusalReason: reason)
        case .afterSend:
            return "The answer may not have arrived. Check Slack."
        case .refusedAfterSend(let reason):
            return Self.sentence(forRefusalReason: reason)
        }
    }

    /// Maps the gateway's own reason token (`AuthorityRefusal.reason`,
    /// `/opt/hermes/gateway/session_authority.py:581-586` — exactly what
    /// `AnswerFrames.RPCReply.error`'s `reason` already carries) to a plain sentence. Never
    /// echoes the raw token: a reason this app doesn't recognise gets a generic sentence instead.
    private static func sentence(forRefusalReason reason: String) -> String {
        switch reason {
        case "permission_denied":
            return "Agent Huddle isn't allowed to answer this request."
        case "invalid_params":
            return "That choice is no longer offered for this request."
        case "stale_generation":
            return "This request has moved on since it was shown. Reopen it and try again."
        case "storage_unavailable":
            return "Hermes couldn't save the answer just now. Try again in a moment."
        default:
            return "Hermes refused the answer. Try again."
        }
    }
}

/// Minimal, type-erasing seam for one open socket (answer lane owns this + its tests):
/// `AnswerSocket` drives it as JSON dictionaries, never raw WebSocket frame types, so a scripted
/// fake needs no networking or JSON encoding of its own.
protocol AnswerConnection: Sendable {
    func send(_ frame: [String: Any]) async throws
    /// One decoded JSON frame; throws (never returns nil) when the socket errors or the peer
    /// closes it — matches `URLSessionWebSocketTask.receive()`'s own contract.
    func receive() async throws -> [String: Any]
    func close() async
}

/// Opens an `AnswerConnection` for a `wss://…/api/ws?token=…` URL (answer lane owns this + its
/// tests; tests inject a fake instead of `URLSessionAnswerTransport`).
protocol AnswerTransport: Sendable {
    func connect(to url: URL) async throws -> AnswerConnection
}

/// Sends answers over the gateway's `/api/ws` (`docs/design/answer-path.md`): connects on demand,
/// authenticates with the caller's own bearer token (no browser ticket — a native client's token
/// works directly as `?token=` on the WS upgrade,
/// `/opt/hermes/hermes_cli/web_server_chat.py:311-324`), attaches to the request's session
/// (`session.resume` — the gateway's own `SUBSCRIPTION_REQUIRED` precondition for
/// `approval.respond`/`clarify.respond`), sends ONE answer, waits for its reply, and closes.
final class AnswerSocket: RequestResponder, @unchecked Sendable {
    private let baseURL: URL?
    private let tokenProvider: (@Sendable () async throws -> String)?
    private let transport: AnswerTransport
    private let replyTimeoutSeconds: UInt64
    private var nextRpcId = 1
    private let lock = NSLock()

    /// Kept compiling for existing call sites until lane `core` wires the real initializer below
    /// into `AgentHuddleApp.swift` (swarm contract 2026-12-25 14:48:14, `AnswerSocket.init(baseURL:
    /// tokenProvider:)`): `respond` always throws `.notImplemented` — it still builds and
    /// validates the real frame first, so a missing `session_id`/`execution_generation` surfaces
    /// end to end even from this stub.
    init() {
        baseURL = nil
        tokenProvider = nil
        transport = URLSessionAnswerTransport()
        replyTimeoutSeconds = 10
    }

    /// Swarm contract (2026-12-25 14:48:14). `transport` defaults to the real
    /// `URLSessionAnswerTransport`; tests inject a scripted fake. `replyTimeoutSeconds` is the
    /// brief's 10s, shortened only in tests so a timeout case doesn't take 10 real seconds.
    init(baseURL: URL, tokenProvider: @escaping @Sendable () async throws -> String,
         transport: AnswerTransport = URLSessionAnswerTransport(), replyTimeoutSeconds: UInt64 = 10) {
        self.baseURL = baseURL
        self.tokenProvider = tokenProvider
        self.transport = transport
        self.replyTimeoutSeconds = replyTimeoutSeconds
    }

    func respond(to request: HuddleRequest, with answer: RequestAnswer) async throws -> AnswerReceipt {
        let answerRpcId = allocateRpcId()
        // Validates session_id/execution_generation/kind-answer shape first (AnswerFrameError) —
        // thrown before any network attempt, and never retried: no connection would fix a card
        // built without them. This build's own `session_id` argument (the ASKED id) is discarded;
        // round-3 item 11 means the frame actually sent is rebuilt per attempt, in `attempt`,
        // once that attempt's own handshake names the id its subscription really lives under.
        guard let askedSessionId = request.sessionId, !askedSessionId.isEmpty else {
            throw AnswerFrameError.missingSessionId
        }
        _ = try AnswerFrames.frame(for: request, answer: answer, sessionId: askedSessionId, rpcId: answerRpcId)
        guard let baseURL, let tokenProvider else {
            throw AnswerSocketError.notImplemented
        }
        do {
            return try await attempt(askedSessionId: askedSessionId, request: request, answer: answer,
                                     answerRpcId: answerRpcId, baseURL: baseURL, tokenProvider: tokenProvider)
        } catch let error as AnswerSocketError where error.retryableBeforeSend {
            return try await attempt(askedSessionId: askedSessionId, request: request, answer: answer,
                                     answerRpcId: answerRpcId, baseURL: baseURL, tokenProvider: tokenProvider)
        }
    }

    /// One full connect-handshake-send-wait-close cycle. `respond` calls this at most twice (the
    /// brief's one retry, and only for a `.beforeSend` failure).
    private func attempt(
        askedSessionId: String, request: HuddleRequest, answer: RequestAnswer, answerRpcId: Int,
        baseURL: URL, tokenProvider: @Sendable () async throws -> String
    ) async throws -> AnswerReceipt {
        let connection = try await openConnection(baseURL: baseURL, tokenProvider: tokenProvider)
        let resolvedSessionId: String
        do {
            resolvedSessionId = try await handshake(sessionId: askedSessionId, on: connection)
        } catch {
            await connection.close()
            throw (error as? AnswerSocketError) ?? .beforeSend(.couldNotConnect)
        }
        // Round-3 item 11: `approval.respond`/`clarify.respond` never resolve a compression
        // continuation themselves (see `AnswerFrames.approvalRespond`'s doc, citing
        // `/opt/hermes/gateway/session_controls.py:521` and `session_authority.py:1549`) — the id
        // this connection actually subscribed under is whatever `handshake` just resolved, not
        // necessarily `askedSessionId`. Already validated once in `respond`; a failure here would
        // mean the resolved id came back empty, which `handshake` itself never returns.
        guard let answerFrame = try? AnswerFrames.frame(for: request, answer: answer, sessionId: resolvedSessionId, rpcId: answerRpcId)
        else {
            await connection.close()
            throw AnswerSocketError.beforeSend(.couldNotConnect)
        }
        do {
            try await connection.send(answerFrame)
        } catch {
            // The frame may already have left the socket: never retry past this point.
            await connection.close()
            throw AnswerSocketError.afterSend
        }
        do {
            let reply = try await Self.awaitReply(answerRpcId, on: connection, timeoutSeconds: replyTimeoutSeconds)
            await connection.close()
            return try Self.receipt(from: reply)
        } catch {
            await connection.close()
            throw (error as? AnswerSocketError) ?? .afterSend
        }
    }

    private func openConnection(
        baseURL: URL, tokenProvider: @Sendable () async throws -> String
    ) async throws -> AnswerConnection {
        do {
            let token = try await tokenProvider()
            let url = try Self.webSocketURL(baseURL: baseURL, token: token)
            return try await transport.connect(to: url)
        } catch SessionControllerError.notSignedIn {
            throw AnswerSocketError.beforeSend(.notSignedIn)
        } catch {
            throw AnswerSocketError.beforeSend(.couldNotConnect)
        }
    }

    /// `session.resume` (the attach `approval.respond`/`clarify.respond` require) and its reply.
    /// Returns the id THIS connection actually subscribed under (the reply's own `session_id`,
    /// round-3 item 11) — falls back to `sessionId` only for a reply shaped so oddly it carries
    /// none (every real gateway reply does, `/opt/hermes/gateway/session_controls.py:1019`).
    /// A refused resume is thrown as `.beforeSend(.refused(reason))`; any other failure (send
    /// error, timeout, dropped connection) propagates untyped and is remapped to
    /// `.beforeSend(.couldNotConnect)` by `attempt`'s catch — either way, still retryable once.
    private func handshake(sessionId: String, on connection: AnswerConnection) async throws -> String {
        let resumeRpcId = allocateRpcId()
        try await connection.send(AnswerFrames.sessionResume(sessionId: sessionId, rpcId: resumeRpcId))
        let reply = try await Self.awaitReply(resumeRpcId, on: connection, timeoutSeconds: replyTimeoutSeconds)
        switch reply {
        case .error(let reason):
            throw AnswerSocketError.beforeSend(.refused(reason))
        case .result(let result):
            guard let resolvedSessionId = result["session_id"] as? String, !resolvedSessionId.isEmpty else {
                return sessionId
            }
            return resolvedSessionId
        }
    }

    private static func receipt(from reply: AnswerFrames.RPCReply) throws -> AnswerReceipt {
        switch reply {
        case .result(let result):
            guard let receipt = AnswerFrames.receipt(from: result) else { throw AnswerSocketError.afterSend }
            return receipt
        case .error(let reason):
            // A definite reply (the gateway saw and refused the answer): not the ambiguous
            // afterSend case, so the real reason is shown instead of "check Slack".
            throw AnswerSocketError.refusedAfterSend(reason)
        }
    }

    private func allocateRpcId() -> Int {
        lock.lock()
        defer { lock.unlock() }
        let id = nextRpcId
        nextRpcId += 1
        return id
    }

    /// `baseURL` (the saved dashboard URL, `http(s)://…`) rewritten to `ws(s)://…/api/ws?token=…`.
    /// Round-3 item 13: `URLComponents.queryItems` leaves a literal `+` un-escaped (valid in a
    /// bare query per RFC 3986), but the server reads the query with form-urlencoded conventions
    /// where `+` means a space — an un-escaped `+` in a base64 token (whose alphabet includes it)
    /// silently corrupts the token. `percentEncodedQuery` bypasses `URLComponents`'s own
    /// query-item encoder so `+` gets escaped too, not just the characters it considers unsafe.
    private static func webSocketURL(baseURL: URL, token: String) throws -> URL {
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            throw AnswerSocketError.beforeSend(.couldNotConnect)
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
        guard let url = components.url else { throw AnswerSocketError.beforeSend(.couldNotConnect) }
        return url
    }

    /// Reads frames from `connection` until one matches `rpcId` (`AnswerFrames.matchedReply`
    /// skips anything else — the unsolicited `gateway.ready` event, another request's reply, any
    /// other session activity) or `timeoutSeconds` passes.
    private static func awaitReply(
        _ rpcId: Int, on connection: AnswerConnection, timeoutSeconds: UInt64
    ) async throws -> AnswerFrames.RPCReply {
        try await withThrowingTaskGroup(of: AnswerFrames.RPCReply.self) { group in
            group.addTask {
                while true {
                    let frame = try await connection.receive()
                    if let reply = AnswerFrames.matchedReply(rpcId: rpcId, in: frame) {
                        return reply
                    }
                }
            }
            group.addTask {
                try await Task.sleep(nanoseconds: timeoutSeconds * 1_000_000_000)
                // `withThrowingTaskGroup` implicitly awaits every child before returning, even a
                // cancelled one: `URLSessionWebSocketTask.receive()` can ignore `Task` cancellation
                // outright and simply never return, which would hang this whole call past its own
                // timeout. Closing the connection FIRST forces that pending `receive()` to fail
                // (the task above throws and finishes) before this task throws — so the group
                // actually unblocks instead of waiting forever on a `receive()` that never will.
                await connection.close()
                throw ReplyTimedOut()
            }
            defer { group.cancelAll() }
            guard let result = try await group.next() else { throw ReplyTimedOut() }
            return result
        }
    }
}

private struct ReplyTimedOut: Error {}

/// `AnswerTransport` over `URLSessionWebSocketTask` (answer lane owns this file).
final class URLSessionAnswerTransport: AnswerTransport {
    func connect(to url: URL) async throws -> AnswerConnection {
        let task = URLSession.shared.webSocketTask(with: url)
        // `URLSessionWebSocketTask` refuses any message over its own default 1 MB cap outright
        // (closes the task with a protocol error) — a transcript-bearing event or a wide
        // `session.resume` reply can exceed that; 16 MB matches `App/Answer/PromptWatcher.swift`'s
        // own transport so neither socket silently drops a legitimate frame.
        task.maximumMessageSize = 16 * 1024 * 1024
        task.resume()
        return URLSessionAnswerConnection(task: task)
    }
}

private struct WireDecodeFailed: Error {}

final class URLSessionAnswerConnection: AnswerConnection, @unchecked Sendable {
    private let task: URLSessionWebSocketTask

    init(task: URLSessionWebSocketTask) {
        self.task = task
    }

    func send(_ frame: [String: Any]) async throws {
        let data = try JSONSerialization.data(withJSONObject: frame)
        guard let text = String(data: data, encoding: .utf8) else { throw WireDecodeFailed() }
        try await task.send(.string(text))
    }

    func receive() async throws -> [String: Any] {
        let message = try await task.receive()
        let text: String
        switch message {
        case .string(let value): text = value
        case .data(let value): text = String(decoding: value, as: UTF8.self)
        @unknown default: throw WireDecodeFailed()
        }
        guard let data = text.data(using: .utf8),
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw WireDecodeFailed()
        }
        return json
    }

    func close() async {
        task.cancel(with: .normalClosure, reason: nil)
    }
}
