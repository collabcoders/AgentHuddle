import Foundation

/// Visible state of one request's answer in flight (round-2 item B.3): the card stays up and
/// keeps its picks on `.failed` so Johnny can retry; `respond` no longer swallows errors.
public enum AnswerOutcome: Equatable, Sendable {
    case sending
    case sent(label: String)
    case alreadyAnswered
    case failed(message: String)
}

/// The label shown on `.sent` (video frame 9: "Allowed ✓").
public enum AnswerResultText {
    public static func sentLabel(kind: RequestKind, answer: RequestAnswer) -> String {
        if kind == .question { return "Sent ✓" }
        if case .choice(let token) = answer, token == "deny" { return "Denied" }
        return "Allowed ✓"
    }
}
