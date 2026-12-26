import Foundation

/// Whether an answer to `GET /api/status` came from a Hermes dashboard this app can sign in to.
/// Asked before the browser opens: the hosting answers a mistyped address with a "right back" page
/// that retries forever, which looks like a dashboard that is down.
public enum DashboardCheck {
    private struct Status: Decodable {
        let auth_flows: [String]
    }

    public static func supportsSignIn(statusCode: Int, data: Data) -> Bool {
        guard statusCode == 200, let status = try? JSONDecoder().decode(Status.self, from: data) else { return false }
        return status.auth_flows.contains("native_pkce")
    }
}
