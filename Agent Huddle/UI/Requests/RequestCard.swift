import SwiftUI

/// Picks the right card shape for a request's kind, adds the queue bar when more than one is
/// waiting (D6), and shows the in-flight/sent/failed answer state (round-2 item B.3). Requests
/// lane owns this file and `PermissionCard.swift`/`QuestionCard.swift`/`QueueBar.swift`, plus
/// `Core/Rules/RequestRules.swift`.
struct RequestCard: View {
    @EnvironmentObject var store: HuddleStore
    let request: HuddleRequest
    let agent: HuddleAgent

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if agent.requests.count > 1 {
                QueueBar(agent: agent, request: request)
            }
            Group {
                switch request.kind {
                case .question:
                    QuestionCard(request: request, agent: agent)
                case .permission:
                    PermissionCard(request: request, agent: agent)
                case .unknown:
                    // D: an unrecognised kind is never answerable — only the Slack escape hatch.
                    UnsupportedRequestCard(request: request, agent: agent)
                }
            }
            .id(request.id)
            if let outcome = store.answerOutcome(for: request) {
                AnswerOutcomeLine(outcome: outcome)
            }
        }
    }
}

struct UnsupportedRequestCard: View {
    @EnvironmentObject var store: HuddleStore
    let request: HuddleRequest
    let agent: HuddleAgent

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(request.summary)
                .font(.system(size: 11.5))
                .foregroundStyle(Color.huddleDim)
                .lineLimit(3)
            PillButton(title: "In Slack") { store.jump(to: agent) }
        }
    }
}

/// `sending` = a small spinner (buttons disable themselves via this same outcome, card-side);
/// `sent(label)` ("Allowed ✓", video frame 9) and `alreadyAnswered` are both one lime line;
/// `failed(message)` is the message in red (the card, picks and text stay, and the buttons go
/// active again — `HuddleStore` keeps `picks`/`otherAnswers` on failure, this view just reflects
/// the outcome).
struct AnswerOutcomeLine: View {
    let outcome: AnswerOutcome

    var body: some View {
        Group {
            switch outcome {
            case .sending:
                HStack(spacing: 5) {
                    ProgressView().controlSize(.small)
                    Text("Sending…").foregroundStyle(Color.huddleDim)
                }
            case .sent(let label):
                Text(label).fontWeight(.semibold).foregroundStyle(Color.huddleLime)
            case .alreadyAnswered:
                Text("Already answered").fontWeight(.semibold).foregroundStyle(Color.huddleLime)
            case .failed(let message):
                Text(message).foregroundStyle(Color.red.opacity(0.85))
            }
        }
        .font(.system(size: 11))
    }
}
