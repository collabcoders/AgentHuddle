import Foundation
import Network

/// What `SessionController` needs from a loopback listener; `LoopbackListener` is the real
/// `Network.framework` implementation, `FakeLoopbackListener` (in `AuthTests`, Mac-only) drives
/// sign-in end to end without a socket.
protocol LoopbackListening: AnyObject {
    var port: Int { get }
    func bind(expectedState: String) async throws
    func waitForCallback(timeout: TimeInterval) async throws -> String
    func stop()
}

/// Errors from `LoopbackListener` (D8/RFC 8252). `SessionController` maps every case to a plain
/// sentence — never shown as a Swift enum name, and never logs the `code`/`state`/`error` values
/// that triggered them.
enum LoopbackError: Error, Equatable, Sendable {
    case bindFailed
    /// The callback's `state` didn't match what this sign-in sent — CSRF/stale-link protection.
    case stateMismatch
    case provider(String)
    /// Round-3 item 4: the real server never sends `error` to the loopback redirect — it answers
    /// 400 itself (`routes.py:487`). A callback with a MATCHING `state` and an `error` query
    /// param can therefore only be a spoofed hit (some other page that guessed or leaked the
    /// state), never a genuine provider error — the one sentence this maps to is always fixed,
    /// never the query string's own (attacker-controlled) text.
    case spoofedError
    case timedOut
    /// `stop()` was called (cancelling, or a second sign-in started) while a callback was pending.
    case cancelled
}

/// Listens on `127.0.0.1` for the PKCE redirect (RFC 8252 loopback, D8; round-2 item 1/2: the
/// listener used to serve only the very first connection and could crash on a double resume).
/// Binds a free loopback-only port, accepts MULTIPLE connections (browsers open spare ones —
/// prefetch, `/favicon.ico` — that must never block the real callback), ignores anything that
/// isn't `GET /callback`, and finishes on the first callback whose `state` matches. A wrong/
/// missing `state` still gets the closing page (never reveals which outcome, so a stray or
/// replayed hit learns nothing) but does NOT end the sign-in — the listener keeps waiting for
/// the real one. Every mutation of this instance's state happens on `queue` (round-2 item 2):
/// `stop()`, the timeout and an arriving callback all touch `continuation`/`listener`/
/// `connections` from different threads (Swift Task cancellation handlers in particular can run
/// on any thread), so funnelling them all through one serial queue is what prevents a double
/// `resume` (an instant crash) and keeps every mutation race-free.
final class LoopbackListener: LoopbackListening {
    private(set) var port: Int = 0
    private let queue = DispatchQueue(label: "com.collabcoders.AgentHuddle.loopback")
    private var listener: NWListener?
    private var connections: [ObjectIdentifier: NWConnection] = [:]
    /// Round-3 item 5: a connection that never sends a request line (or keeps sending garbage
    /// past the cap below) is dropped rather than held/buffered forever — a crude slowloris-
    /// style connection must not pin resources indefinitely. Injectable for tests (default 10s
    /// in production).
    private let lineTimeout: TimeInterval
    private var lineTimeouts: [ObjectIdentifier: DispatchWorkItem] = [:]
    /// Round-3 item 5: the request line (everything before the first `\n`) is capped at 16 KB —
    /// a connection that never sends a newline within that cap is dropped, never buffered
    /// without bound.
    private static let maxRequestLineBytes = 16 * 1024
    private var expectedState = ""
    private var continuation: CheckedContinuation<String, Error>?
    private var timeoutWorkItem: DispatchWorkItem?
    /// Set (on `queue`) when the listener's outcome is decided before `waitForCallback` has
    /// installed its continuation — either a callback that arrived in the gap between `bind()`
    /// returning and the caller invoking `waitForCallback` (round-2 item 2: "a callback that
    /// arrives before `waitForCallback` must not be lost"), or `stop()` firing first (item 2:
    /// "cancelling before `waitForCallback` starts must still end it" — `withTaskCancellationHandler`
    /// invokes `onCancel` synchronously, before `operation` runs at all, when the task is already
    /// cancelled). `waitForCallback` consumes this immediately instead of waiting forever.
    private var pendingOutcome: Result<String, Error>?

    /// "You can close this tab." is shown on EVERY outcome (success, wrong state, provider
    /// error) — the loopback page never reveals which, so a stray/replayed hit learns nothing.
    private static let closePageHTML = "<html><body>You can close this tab.</body></html>"

    init(lineTimeout: TimeInterval = 10) {
        self.lineTimeout = lineTimeout
    }

    /// Binds a free `127.0.0.1` port and fixes the `state` this attempt will accept (round-2
    /// post-CI fix: `expectedState` must be known from the very FIRST connection accepted, not
    /// only once `waitForCallback` is called — a callback that arrives in that gap used to be
    /// compared against the default `""` and wrongly treated as a state mismatch, so it was
    /// never completed, which then left `waitForCallback` with nothing to do but time out). Any
    /// previous listener/pending outcome is discarded first (D8: starting a second sign-in
    /// closes the first). Throws `.bindFailed` if the OS refuses every port. All mutation
    /// happens inside one `queue.async` block so a concurrent `stop()` can never interleave with
    /// this setup.
    func bind(expectedState: String) async throws {
        try await withCheckedThrowingContinuation { (bindContinuation: CheckedContinuation<Void, Error>) in
            queue.async { [weak self] in
                guard let self else { return }
                self.stopLocked()
                self.pendingOutcome = nil // a fresh attempt discards any stale outcome from before
                self.expectedState = expectedState

                let parameters = NWParameters.tcp
                parameters.requiredLocalEndpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: .any)
                guard let listener = try? NWListener(using: parameters) else {
                    bindContinuation.resume(throwing: LoopbackError.bindFailed)
                    return
                }
                self.listener = listener
                var resumed = false
                listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
                listener.stateUpdateHandler = { [weak self] state in
                    guard let self else { return }
                    switch state {
                    case .ready:
                        guard !resumed else { return }
                        resumed = true
                        self.port = Int(listener.port?.rawValue ?? 0)
                        bindContinuation.resume()
                    case .failed, .cancelled:
                        guard !resumed else { return }
                        resumed = true
                        bindContinuation.resume(throwing: LoopbackError.bindFailed)
                    default:
                        break
                    }
                }
                listener.start(queue: self.queue)
            }
        }
    }

    /// Suspends until the first valid callback arrives, `stop()` is called, or `timeout` elapses
    /// — or returns/throws immediately if that outcome is already pending (see `pendingOutcome`).
    func waitForCallback(timeout: TimeInterval = 300) async throws -> String {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, Error>) in
            queue.async { [weak self] in
                guard let self else {
                    continuation.resume(throwing: LoopbackError.cancelled)
                    return
                }
                if let pending = self.pendingOutcome {
                    self.pendingOutcome = nil
                    switch pending {
                    case .success(let code): continuation.resume(returning: code)
                    case .failure(let error): continuation.resume(throwing: error)
                    }
                    return
                }
                self.continuation = continuation
                let work = DispatchWorkItem { [weak self] in self?.finishLocked(.failure(LoopbackError.timedOut)) }
                self.timeoutWorkItem = work
                self.queue.asyncAfter(deadline: .now() + timeout, execute: work)
            }
        }
    }

    /// Safe to call from ANY thread (a Task cancellation handler in particular) — always
    /// marshals onto `queue` rather than touching state directly.
    func stop() {
        queue.async { [weak self] in self?.stopLocked() }
    }

    // MARK: - All of the below only ever runs on `queue`

    private func stopLocked() {
        timeoutWorkItem?.cancel()
        timeoutWorkItem = nil
        listener?.cancel()
        listener = nil
        for (_, connection) in connections { connection.cancel() }
        connections.removeAll()
        for work in lineTimeouts.values { work.cancel() }
        lineTimeouts.removeAll()
        port = 0
        if let continuation {
            self.continuation = nil
            continuation.resume(throwing: LoopbackError.cancelled)
        } else if pendingOutcome == nil {
            pendingOutcome = .failure(LoopbackError.cancelled)
        }
    }

    private func accept(_ connection: NWConnection) {
        // Round-2 item 1: every connection is accepted (not just the first) — a browser's spare
        // connection (prefetch, `/favicon.ico`) must never block the real callback from a
        // different, later connection.
        let id = ObjectIdentifier(connection)
        connections[id] = connection
        connection.stateUpdateHandler = { [weak self, weak connection] state in
            if case .failed = state {
                connection?.cancel()
                if let connection { self?.forgetConnection(connection) }
            }
        }
        connection.start(queue: queue)
        // Round-3 item 5: no request line within `lineTimeout` drops the connection outright.
        let timeoutWork = DispatchWorkItem { [weak self, weak connection] in
            guard let self, let connection else { return }
            self.dropConnection(connection)
        }
        lineTimeouts[id] = timeoutWork
        queue.asyncAfter(deadline: .now() + lineTimeout, execute: timeoutWork)
        receive(on: connection, buffered: Data())
    }

    private func receive(on connection: NWConnection, buffered: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            var buffer = buffered
            if let data { buffer.append(data) }
            if let requestLine = Self.firstLine(of: buffer) {
                let id = ObjectIdentifier(connection)
                self.lineTimeouts[id]?.cancel()
                self.lineTimeouts.removeValue(forKey: id)
                self.handle(requestLine: requestLine, connection: connection)
            } else if isComplete || error != nil || buffer.count > Self.maxRequestLineBytes {
                // Round-3 item 5: capped at 16 KB — never buffered without bound.
                self.dropConnection(connection)
            } else {
                self.receive(on: connection, buffered: buffer)
            }
        }
    }

    private static func firstLine(of data: Data) -> String? {
        guard let newline = data.firstIndex(of: 0x0A) else { return nil }
        let lineData = data[data.startIndex..<newline]
        return String(data: lineData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func handle(requestLine: String, connection: NWConnection) {
        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2, parts[0] == "GET",
              let components = URLComponents(string: "http://127.0.0.1" + parts[1]),
              components.path == "/callback" else {
            // Round-2 item 1: not our callback (wrong method/path) — ignore it entirely and
            // keep listening; no page, no outcome.
            closeWithoutResponding(connection)
            return
        }
        var values: [String: String] = [:]
        for item in components.queryItems ?? [] where item.value != nil {
            values[item.name] = item.value
        }
        // Round-3 item 4: check `state` FIRST for every callback, including one with `error` set
        // — the old order let ANY page that merely hit this port (no state needed at all) end
        // the sign-in and show its own URL text in the app.
        guard let state = values["state"], state == expectedState else {
            // Round-2 item 1: wrong/missing state gets the SAME page (never reveals which
            // outcome) but must NOT end the sign-in — could be a stray or replayed hit.
            respondWithoutFinishing(connection)
            return
        }
        if values["error"] != nil {
            // The real server never sends `error` here (`routes.py:487` answers 400 itself) —
            // this can only be spoofed. One fixed sentence; never the query string's own text.
            respond(connection, thenFinish: .failure(LoopbackError.spoofedError))
            return
        }
        guard let code = values["code"] else {
            respond(connection, thenFinish: .failure(LoopbackError.provider("missing code")))
            return
        }
        respond(connection, thenFinish: .success(code))
    }

    private func forgetConnection(_ connection: NWConnection) {
        let id = ObjectIdentifier(connection)
        connections.removeValue(forKey: id)
        lineTimeouts[id]?.cancel()
        lineTimeouts.removeValue(forKey: id)
    }

    private func dropConnection(_ connection: NWConnection) {
        connection.cancel()
        forgetConnection(connection)
    }

    private func closeWithoutResponding(_ connection: NWConnection) {
        dropConnection(connection)
    }

    private func respondWithoutFinishing(_ connection: NWConnection) {
        sendClosePage(connection) { [weak self] in
            self?.forgetConnection(connection)
        }
    }

    private func respond(_ connection: NWConnection, thenFinish result: Result<String, Error>) {
        sendClosePage(connection) { [weak self] in
            self?.forgetConnection(connection)
            self?.finishLocked(result)
        }
    }

    private func sendClosePage(_ connection: NWConnection, completion: @escaping () -> Void) {
        let body = Self.closePageHTML
        let response = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\n"
            + "Content-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
        connection.send(content: Data(response.utf8), completion: .contentProcessed { [weak self] _ in
            connection.cancel()
            self?.queue.async { completion() }
        })
    }

    /// Finishing cancels the WHOLE listener (round-2 item 1: "finish on the first valid
    /// callback") — nothing else it could accept afterward matters. If no one is waiting yet,
    /// the result is parked in `pendingOutcome` for the next `waitForCallback` call to pick up.
    private func finishLocked(_ result: Result<String, Error>) {
        timeoutWorkItem?.cancel()
        timeoutWorkItem = nil
        listener?.cancel()
        listener = nil
        for (_, connection) in connections { connection.cancel() }
        connections.removeAll()
        for work in lineTimeouts.values { work.cancel() }
        lineTimeouts.removeAll()
        guard let continuation else {
            pendingOutcome = result
            return
        }
        self.continuation = nil
        switch result {
        case .success(let code): continuation.resume(returning: code)
        case .failure(let error): continuation.resume(throwing: error)
        }
    }
}
