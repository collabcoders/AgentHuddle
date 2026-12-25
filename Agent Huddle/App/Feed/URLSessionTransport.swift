import Foundation

/// `HTTPTransport` over `URLSession` (feed lane owns this file, extended claim per round-2 item
/// C). Builds a real request with the bearer token; the feed lane adds timeout/retry/
/// error-mapping policy before this is production use.
final class URLSessionTransport: HTTPTransport {
    func get(_ url: URL, bearerToken: String) async throws -> Data {
        var request = URLRequest(url: url)
        request.setValue("Bearer \(bearerToken)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLSessionTransportError.badStatus
        }
        return data
    }
}

enum URLSessionTransportError: Error, Equatable, Sendable {
    case badStatus
}
