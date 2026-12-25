import Foundation

/// Status strings verbatim from the reference video (`docs/reference/video-spec.md`), lower
/// case: `needs permission`, `asks a question`. One Core place both `RowText` (list lane) and
/// `DetailText` (detail lane) call, so the two screens can never drift apart (round-2 item E).
public enum StatusText {
    public static func subtitle(for agent: HuddleAgent) -> String {
        if let request = agent.requests.first {
            switch request.kind {
            case .permission: return "needs permission"
            case .question: return "asks a question"
            case .unknown: return "unsupported request"
            }
        }
        switch agent.state {
        case .done: return "done"
        case .failed: return "failed"
        case .idle: return "idle"
        default: return agent.statusLine
        }
    }
}
