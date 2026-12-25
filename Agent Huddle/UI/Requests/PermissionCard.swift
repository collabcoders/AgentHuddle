import SwiftUI

/// "needs permission" card (D6): the command, Allow/Deny, jump to Slack. Requests lane owns
/// this file. Round 2: a prompt with `hasJobs` (a batched schedule card) offers only Deny and
/// "In Slack" — this app never builds the `include` answer that kind of prompt needs (item D).
struct PermissionCard: View {
    @EnvironmentObject var store: HuddleStore
    let request: HuddleRequest
    let agent: HuddleAgent

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(request.summary)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(Color.white.opacity(0.85))
                .lineLimit(3)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.huddleInset))
            HStack(spacing: 6) {
                if !request.hasJobs {
                    PillButton(title: "Allow", primary: true) { store.allow(request) }
                }
                PillButton(title: "Deny") { store.deny(request) }
                PillButton(title: "In Slack") { store.jump(to: agent) }
            }
            KeyHints(hints: keyHints)
        }
    }

    private var keyHints: [String] {
        var hints = request.hasJobs ? [] : ["↩ Allow", "D Deny"]
        if store.queuePosition(of: request, in: agent).count > 1 { hints.append("← → Switch") }
        hints.append("Esc Close")
        return hints
    }
}
