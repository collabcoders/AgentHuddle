import Foundation

/// How this launch behaves, decided from the environment alone.
public enum LaunchMode: Equatable, Sendable {
    case snapshots(directory: String)
    /// CI's "App opens" check and the unit-test host: nothing on screen, no network, no Keychain.
    case headless
    case normal(opensPanel: Bool)
}

public enum LaunchRules {
    public static func mode(environment: [String: String]) -> LaunchMode {
        if let directory = environment["HUDDLE_SNAPSHOT_DIR"] { return .snapshots(directory: directory) }
        let testHostKeys = ["XCTestConfigurationFilePath", "XCTestBundlePath", "XCTestSessionIdentifier"]
        if environment["HUDDLE_CI_HEADLESS"] != nil || testHostKeys.contains(where: { environment[$0] != nil }) {
            return .headless
        }
        return .normal(opensPanel: environment["HUDDLE_BACKGROUND"] == nil)
    }
}
