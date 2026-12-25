import Foundation

/// Which kind of team member a `HuddleAgent` row represents. Drives nothing on its own (no
/// icon/colour table yet — that is Presentation's job); it exists so the feed can say who it is.
public enum AgentRole: String, Codable, Equatable, Sendable {
    case executive
    case pm
    case developer
    case reviewer
    /// Set when the feed sends a role string we don't recognise yet (forward compatibility with
    /// the Python feed lane). Never thrown; always decodes successfully.
    case other

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = AgentRole(rawValue: raw) ?? .other
    }
}
