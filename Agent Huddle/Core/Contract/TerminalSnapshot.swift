import Foundation

/// The last command an agent ran and its output tail, shown in the detail screen's Terminal
/// panel. The feed caps and redacts this before it ever reaches the app (`docs/design/link-probe.md`).
public struct TerminalSnapshot: Codable, Equatable, Sendable {
    public let command: String
    public let output: String

    public init(command: String, output: String) {
        self.command = command
        self.output = output
    }
}
