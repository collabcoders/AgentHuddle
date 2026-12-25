import SwiftUI

/// Picks the right card shape for a request's kind and adds the queue bar when more than one
/// is waiting (D6). Requests lane owns this file and `PermissionCard.swift`/`QuestionCard.swift`/
/// `QueueBar.swift`, plus `Core/Rules/RequestRules.swift`.
struct RequestCard: View {
    let request: HuddleRequest
    let agent: HuddleAgent

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if agent.requests.count > 1 {
                QueueBar(agent: agent, request: request)
            }
            Group {
                if request.kind == .question {
                    QuestionCard(request: request, agent: agent)
                } else {
                    PermissionCard(request: request, agent: agent)
                }
            }
            .id(request.id)
        }
    }
}
