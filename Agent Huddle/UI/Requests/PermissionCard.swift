import SwiftUI

/// "needs permission" card (D6): the command, Allow/Deny, jump to Slack. Requests lane owns
/// this file.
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
                PillButton(title: "Allow", primary: true) { store.allow(request) }
                PillButton(title: "Deny") { store.deny(request) }
                PillButton(title: "In Slack") { store.jump(to: agent) }
            }
        }
    }
}
