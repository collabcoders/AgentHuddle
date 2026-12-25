import Foundation
#if canImport(HuddleCore)
import HuddleCore
#endif

/// `HTTPTransport` over `URLSession` (feed lane owns this file, extended claim per round-2 item
/// C). Ephemeral session (no cookies, no cache), a 15s timeout, a 5 MB body cap, and a redirect
/// delegate that never lets the Bearer token follow a redirect to a different host
/// (`RedirectPolicy.mayFollow`, `Core/Feed/FeedClient.swift`).
final class URLSessionTransport: NSObject, HTTPTransport, URLSessionTaskDelegate, @unchecked Sendable {
    /// Body size cap (feed brief): a feed this large is a bug or an attack, not something to
    /// hold entirely in memory.
    private static let maxBodyBytes = 5 * 1024 * 1024

    /// Set for the lifetime of each `get()` call so the redirect delegate (called on the
    /// session's own queue, concurrently with nothing else from this type) can resend the same
    /// token on a same-host redirect without `URLSession`'s own (version-dependent) default
    /// header-forwarding behaviour being relied on.
    private let lock = NSLock()
    private var inFlightBearerToken: String?

    private lazy var session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 15
        return URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    }()

    func get(_ url: URL, bearerToken: String) async throws -> TransportResponse {
        var request = URLRequest(url: url)
        request.setValue("Bearer \(bearerToken)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 15

        lock.lock()
        inFlightBearerToken = bearerToken
        lock.unlock()
        defer {
            lock.lock()
            inFlightBearerToken = nil
            lock.unlock()
        }

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw URLSessionTransportError.invalidResponse
        }
        guard data.count <= Self.maxBodyBytes else {
            throw URLSessionTransportError.bodyTooLarge
        }
        return TransportResponse(
            statusCode: http.statusCode, data: data,
            contentType: http.value(forHTTPHeaderField: "Content-Type")
        )
    }

    /// Never forwards the Bearer token to a different host (`RedirectPolicy.mayFollow`): a
    /// cross-host redirect is not followed at all (`completionHandler(nil)` — the redirect
    /// response itself becomes the final response, with nothing of ours sent to the new host); a
    /// same-host redirect is followed with the same token re-attached explicitly.
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) {
        guard let originalURL = task.originalRequest?.url, let redirectedURL = request.url,
              RedirectPolicy.mayFollow(from: originalURL, to: redirectedURL)
        else {
            completionHandler(nil)
            return
        }
        var redirected = request
        lock.lock()
        let token = inFlightBearerToken
        lock.unlock()
        if let token {
            redirected.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        completionHandler(redirected)
    }
}

enum URLSessionTransportError: Error, Equatable, Sendable {
    case invalidResponse
    case bodyTooLarge
}
