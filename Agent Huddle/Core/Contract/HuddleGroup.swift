import Foundation

/// One top-level list row: a project/PM with activity (D4, his answer "A" — grouped).
public struct HuddleGroup: Codable, Equatable, Sendable {
    public let id: String
    /// The project name shown on the row.
    public let title: String
    /// Deep link to the group's Slack channel/thread. Nil when there isn't one yet.
    public let slackUrl: String?
    /// PM first, then each developer/reviewer, in the order the team screen shows them.
    public let agents: [HuddleAgent]

    private enum CodingKeys: String, CodingKey {
        case id, title
        case slackUrl = "slack_url"
        case agents
    }

    public init(id: String, title: String, slackUrl: String?, agents: [HuddleAgent]) {
        self.id = id
        self.title = title
        self.slackUrl = slackUrl
        self.agents = agents
    }
}

/// The whole feed payload, as returned by the `huddle` dashboard plugin (or built by `DemoTeam`).
public struct HuddleFeed: Codable, Equatable, Sendable {
    /// Bumped if the wire shape ever changes incompatibly; always `1` today.
    public let version: Int
    public let generatedAt: Double
    public let groups: [HuddleGroup]

    private enum CodingKeys: String, CodingKey {
        case version
        case generatedAt = "generated_at"
        case groups
    }

    public init(version: Int, generatedAt: Double, groups: [HuddleGroup]) {
        self.version = version
        self.generatedAt = generatedAt
        self.groups = groups
    }
}
