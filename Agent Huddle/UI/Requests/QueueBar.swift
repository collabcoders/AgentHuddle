import SwiftUI

/// Shown above a card when more than one request is queued for the same agent (D6's "queue"
/// demo variant). Requests lane owns this file.
struct QueueBar: View {
    let agent: HuddleAgent
    let request: HuddleRequest

    var body: some View {
        let index = (agent.requests.firstIndex { $0.id == request.id } ?? 0) + 1
        HStack(spacing: 6) {
            Spacer(minLength: 0)
            Text("\(index) of \(agent.requests.count)")
                .font(.system(size: 10.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(Color.huddleDim)
        }
        .frame(height: 22)
    }
}
