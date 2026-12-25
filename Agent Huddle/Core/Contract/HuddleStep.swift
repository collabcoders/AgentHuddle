import Foundation

/// One line in an agent's checklist (the video's "Read final-cut-transcript.md" rows).
public struct HuddleStep: Codable, Equatable, Sendable {
    /// Stable id for diffing/animating the checklist across feed polls.
    public let id: String
    /// Which icon to show (`Core/Presentation` maps this to an SF Symbol).
    public let kind: StepKind
    /// The step's own text, verbatim from the tool call that produced it.
    public let label: String
    /// pending / running / done / failed — `running` is the one shown with a spinner.
    public let state: StepState

    public init(id: String, kind: StepKind, label: String, state: StepState) {
        self.id = id
        self.kind = kind
        self.label = label
        self.state = state
    }
}
