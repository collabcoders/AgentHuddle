import Foundation

/// What kind of action a `HuddleStep` represents, for picking its icon in Presentation.
public enum StepKind: String, Codable, Equatable, Sendable {
    case terminal
    case edit
    case read
    case search
    case web
    case agent
    /// Unknown step kind strings decode here rather than throwing, so a new tool the team
    /// starts using never breaks feed decoding.
    case other

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = StepKind(rawValue: raw) ?? .other
    }
}

/// Where a `HuddleStep` is in its own lifecycle (distinct from `AgentState`, which is the whole
/// agent's state).
public enum StepState: String, Codable, Equatable, Sendable {
    case pending
    case running
    case done
    case failed

    /// Unknown step-state strings decode to `.pending`: the step simply hasn't started yet,
    /// never silently marked done or failed.
    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = StepState(rawValue: raw) ?? .pending
    }
}
