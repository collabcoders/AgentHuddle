import Foundation

/// One choice in a `HuddleQuestion` (the video's "The pain one" / "The number one" rows).
public struct QuestionOption: Codable, Equatable, Sendable {
    public let label: String
    /// Optional sub-line under the label (e.g. "Matches the brand"). Nil when the option is
    /// just a label.
    public let detail: String?

    public init(label: String, detail: String?) {
        self.label = label
        self.detail = detail
    }
}

/// One question inside a `HuddleRequest` of kind `.question`. A request can carry more than one
/// question (a multi-part `AskUserQuestion` call).
public struct HuddleQuestion: Codable, Equatable, Sendable {
    public let id: String
    /// The small uppercase tag above the question text (the video's `HOOK`). Nil when the tool
    /// call didn't supply one.
    public let header: String?
    public let text: String
    public let options: [QuestionOption]
    /// true = checkboxes (pick any number), false = radio buttons (pick exactly one).
    public let multiSelect: Bool

    private enum CodingKeys: String, CodingKey {
        case id, header, text, options
        case multiSelect = "multi_select"
    }

    public init(id: String, header: String?, text: String, options: [QuestionOption], multiSelect: Bool) {
        self.id = id
        self.header = header
        self.text = text
        self.options = options
        self.multiSelect = multiSelect
    }
}
