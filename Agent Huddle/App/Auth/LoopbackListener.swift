import Foundation
import Network

/// What `SessionController` needs from a loopback listener; `LoopbackListener` is the real
/// `Network.framework` implementation, `FakeLoopbackListener` (in `AuthTests`, Mac-only) drives
/// sign-in end to end without a socket.
protocol LoopbackListening: AnyObject {
    var port: Int { get }
    func bind() async throws
    func waitForCallback(expectedState: String, timeout: TimeInterval) async throws -> String
    func stop()
}

/// Errors from `LoopbackListener` (D8/RFC 8252). `SessionController` maps every case to a plain
/// sentence — never shown as a Swift enum name, and never logs the `code`/`state`/`error` values
/// that triggered them.
enum LoopbackError: Error, Equatable, Sendable {
    case bindFailed
    /// The callback's `state` didn't match what this sign-in sent — CSRF/stale-link protection.
    case stateMismatch
    /// The provider sent back an `error` query param (e.g. the user denied/cancelled upstream).
    case provider(String)
    case timedOut
    /// `stop()` was called (cancelling, or a second sign-in started) while a callback was pending.
    case cancelled
}

/// Listens on `127.0.0.1` for exactly one PKCE redirect (RFC 8252 loopback, D8). Binds a free
/// loopback-only port, accepts one callback, verifies `state`, answers with a small page, then
/// closes. Times out after 5 minutes (the default). `stop()` — called explicitly, by a timeout,
/// or by starting a second sign-in (`SessionController` always calls `bind()` fresh, which stops
/// any previous listener first) — closes the socket and fails any pending wait with `.cancelled`.
final class LoopbackListener: LoopbackListening {
    private(set) var port: Int = 0
    private let queue = DispatchQueue(label: "com.collabcoders.AgentHuddle.loopback")
    private var listener: NWListener?
    private var connection: NWConnection?
    private var expectedState = ""
    private var continuation: CheckedContinuation<String, Error>?
    private var timeoutWorkItem: DispatchWorkItem?

    /// "You can close this tab." is shown on EVERY outcome (success, wrong state, provider
    /// error) — the loopback page never reveals which, so a stray/replayed hit learns nothing.
    private static let closePageHTML = "<html><body>You can close this tab.</body></html>"

    /// Binds a free `127.0.0.1` port. Any previous listener is stopped first (D8: starting a
    /// second sign-in closes the first). Throws `.bindFailed` if the OS refuses every port.
    func bind() async throws {
        stop()
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let parameters = NWParameters.tcp
            parameters.requiredLocalEndpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: .any)
            guard let listener = try? NWListener(using: parameters) else {
                continuation.resume(throwing: LoopbackError.bindFailed)
                return
            }
            self.listener = listener
            var resumed = false
            listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
            listener.stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready:
                    guard !resumed else { return }
                    resumed = true
                    self?.port = Int(listener.port?.rawValue ?? 0)
                    continuation.resume()
                case .failed, .cancelled:
                    guard !resumed else { return }
                    resumed = true
                    continuation.resume(throwing: LoopbackError.bindFailed)
                default:
                    break
                }
            }
            listener.start(queue: queue)
        }
    }

    /// Suspends until the one callback arrives, `stop()` is called, or `timeout` elapses.
    func waitForCallback(expectedState: String, timeout: TimeInterval = 300) async throws -> String {
        self.expectedState = expectedState
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, Error>) in
            self.continuation = continuation
            let work = DispatchWorkItem { [weak self] in self?.finish(.failure(LoopbackError.timedOut)) }
            timeoutWorkItem = work
            queue.asyncAfter(deadline: .now() + timeout, execute: work)
        }
    }

    func stop() {
        timeoutWorkItem?.cancel()
        timeoutWorkItem = nil
        listener?.cancel()
        listener = nil
        connection?.cancel()
        connection = nil
        port = 0
        if let continuation {
            self.continuation = nil
            continuation.resume(throwing: LoopbackError.cancelled)
        }
    }

    // MARK: - Accepting the one callback

    private func accept(_ connection: NWConnection) {
        // Only the first connection is ever served; anything after that (a stray retry, a
        // browser prefetch) is refused, never redeems a second time.
        guard self.connection == nil else {
            connection.cancel()
            return
        }
        self.connection = connection
        connection.stateUpdateHandler = { [weak connection] state in
            if case .failed = state { connection?.cancel() }
        }
        connection.start(queue: queue)
        receive(on: connection, buffered: Data())
    }

    private func receive(on connection: NWConnection, buffered: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            var buffer = buffered
            if let data { buffer.append(data) }
            if let requestLine = Self.firstLine(of: buffer) {
                self.handle(requestLine: requestLine, connection: connection)
            } else if isComplete || error != nil {
                connection.cancel()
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
        guard parts.count >= 2, let components = URLComponents(string: "http://127.0.0.1" + parts[1]) else {
            respond(connection, thenFinish: .failure(LoopbackError.provider("malformed callback")))
            return
        }
        var values: [String: String] = [:]
        for item in components.queryItems ?? [] where item.value != nil {
            values[item.name] = item.value
        }
        if let error = values["error"] {
            respond(connection, thenFinish: .failure(LoopbackError.provider(error)))
            return
        }
        guard let state = values["state"], state == expectedState else {
            respond(connection, thenFinish: .failure(LoopbackError.stateMismatch))
            return
        }
        guard let code = values["code"] else {
            respond(connection, thenFinish: .failure(LoopbackError.provider("missing code")))
            return
        }
        respond(connection, thenFinish: .success(code))
    }

    private func respond(_ connection: NWConnection, thenFinish result: Result<String, Error>) {
        let body = Self.closePageHTML
        let response = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\n"
            + "Content-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
        connection.send(content: Data(response.utf8), completion: .contentProcessed { [weak self] _ in
            connection.cancel()
            self?.finish(result)
        })
    }

    private func finish(_ result: Result<String, Error>) {
        timeoutWorkItem?.cancel()
        timeoutWorkItem = nil
        listener?.cancel()
        listener = nil
        connection = nil
        guard let continuation else { return }
        self.continuation = nil
        switch result {
        case .success(let code): continuation.resume(returning: code)
        case .failure(let error): continuation.resume(throwing: error)
        }
    }
}
