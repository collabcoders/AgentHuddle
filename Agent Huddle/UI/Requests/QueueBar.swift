import SwiftUI

/// Shown above a card when more than one request is queued for the same agent (D6's "queue"
/// demo variant), with prev/next to move between them (round-2 item B.6). Requests lane owns
/// this file.
struct QueueBar: View {
    @EnvironmentObject var store: HuddleStore
    let agent: HuddleAgent
    let request: HuddleRequest

    var body: some View {
        let position = store.queuePosition(of: request, in: agent)
        HStack(spacing: 6) {
            Spacer(minLength: 0)
            if position.count > 1 {
                Text("\(position.index) of \(position.count)")
                    .font(.system(size: 10.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Color.huddleDim)
                HStack(spacing: 0) {
                    IconButton(symbol: "chevron.left", help: "Previous request (←)") { store.moveInQueue(agent, by: -1) }
                    IconButton(symbol: "chevron.right", help: "Next request (→)") { store.moveInQueue(agent, by: 1) }
                }
            }
        }
        .frame(height: 22)
    }
}
