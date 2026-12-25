import SwiftUI

/// The Terminal panel (D5's "`$ npx hyperframes render …`" block). Detail lane owns this file.
struct TerminalPanel: View {
    let snapshot: TerminalSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(DetailText.terminalLines(snapshot).enumerated()), id: \.offset) { index, line in
                Text(line)
                    .foregroundStyle(index == 0 ? Color.huddleLime : Color.white.opacity(0.7))
                    .lineLimit(5)
            }
        }
        .font(.system(size: 10.5, design: .monospaced))
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.huddleInset))
        .overlay(alignment: .topTrailing) {
            Image(systemName: "terminal")
                .font(.system(size: 10))
                .foregroundStyle(Color.huddleFaint)
                .padding(8)
        }
    }
}

/// Assembles the whole detail screen: header content, open request card, checklist, terminal.
/// Detail lane owns this file.
struct DetailScreen: View {
    @EnvironmentObject var store: HuddleStore
    let agent: HuddleAgent

    private var request: HuddleRequest? { store.focusedRequest(for: agent) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                RobotAvatar(color: store.robotColor(for: agent.id), size: 34, active: agent.state == .working)
                VStack(alignment: .leading, spacing: 2) {
                    Text(agent.title).font(.system(size: 14, weight: .semibold)).lineLimit(2)
                    Text(DetailText.headerSubtitle(for: agent))
                        .font(.system(size: 12))
                        .foregroundStyle(agent.requests.isEmpty ? Color.huddleDim : Color.huddleLime)
                    ProgressRow(agent: agent, large: true).padding(.top, 5)
                }
            }
            if let request {
                RequestCard(request: request, agent: agent)
            }
            if !store.compact {
                Checklist(agent: agent)
            }
            if let terminal = agent.terminal, !store.compact {
                TerminalPanel(snapshot: terminal)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.huddleCard))
        .overlay(
            // Round-2 item E: the lime outline on detail too, not only the list.
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(request == nil ? Color.huddleStroke : Color.huddleLime.opacity(0.75), lineWidth: 1)
        )
    }
}
