import Foundation

/// Minimal transport seam so the feed client is testable without real networking (feed lane
/// owns this file and its tests).
public protocol HTTPTransport: Sendable {
    func get(_ url: URL, bearerToken: String) async throws -> Data
}

public enum FeedClientError: Error, Equatable, Sendable {
    case signedOut
}

/// Polls the `huddle` dashboard plugin over an injected transport (feed lane owns this file).
public final class FeedClient: FeedSource, @unchecked Sendable {
    private let baseURL: URL
    private let transport: HTTPTransport
    private let tokenProvider: @Sendable () -> String?

    public init(baseURL: URL, transport: HTTPTransport, tokenProvider: @escaping @Sendable () -> String?) {
        self.baseURL = baseURL
        self.transport = transport
        self.tokenProvider = tokenProvider
    }

    public func fetch() async throws -> HuddleFeed {
        guard let token = tokenProvider() else { throw FeedClientError.signedOut }
        let url = baseURL.appendingPathComponent("api/plugins/huddle/feed")
        let data = try await transport.get(url, bearerToken: token)
        return try JSONDecoder().decode(HuddleFeed.self, from: data)
    }
}

/// Polling/staleness rule (D12: the list never goes quietly stale).
public enum FeedStaleness {
    public static func linkState(lastSuccessAt: Double?, now: Double, staleAfterSeconds: Double = 30) -> LinkState {
        guard let lastSuccessAt else { return .connecting }
        let age = now - lastSuccessAt
        return age > staleAfterSeconds ? .stale(since: lastSuccessAt) : .live
    }
}
