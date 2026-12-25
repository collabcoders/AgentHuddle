import SwiftUI

/// The team screen (D4): header with back chevron, then PM first and each member as a row.
/// List lane owns this file.
struct TeamHeader: View {
    @EnvironmentObject var store: HuddleStore
    let group: HuddleGroup?

    var body: some View {
        HStack(spacing: 6) {
            IconButton(symbol: "chevron.left", help: "Back") { store.back() }
            Text(group?.title ?? "Team").font(.system(size: 13, weight: .semibold)).lineLimit(1)
            Spacer()
            HeaderControls()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 9)
    }
}

struct TeamScreen: View {
    let group: HuddleGroup

    var body: some View {
        VStack(spacing: 6) {
            ForEach(group.agents, id: \.id) { agent in
                AgentRow(agent: agent)
            }
        }
    }
}

/// One member row inside the team screen (PM or developer/reviewer).
struct AgentRow: View {
    @EnvironmentObject var store: HuddleStore
    let agent: HuddleAgent
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                RobotAvatar(color: .robot(for: agent.id), size: 26, active: agent.state == .working, dim: agent.requests.isEmpty && agent.state != .working)
                VStack(alignment: .leading, spacing: 2) {
                    Text(agent.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text(RowText.subtitle(for: agent))
                        .font(.system(size: 11.5))
                        .foregroundStyle(agent.requests.isEmpty ? Color.huddleDim : Color.huddleLime)
                        .lineLimit(1)
                    if !store.compact {
                        ProgressRow(agent: agent).padding(.top, 4)
                    }
                }
            }
            .overlay(alignment: .topTrailing) {
                HStack(spacing: 0) {
                    IconButton(symbol: "arrow.up.forward", help: "Jump to Slack") { store.jump(to: agent) }
                    IconButton(symbol: "xmark", help: "Cross off") { store.dismiss(agent) }
                }
                .offset(x: 4, y: -4)
                .opacity(hovering ? 1 : 0)
            }
            if let request = agent.requests.first {
                RequestCard(request: request, agent: agent)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(hovering ? Color.huddleCardHover : Color.huddleCard))
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onTapGesture { store.openAgent(agent) }
        .onHover { hovering = $0 }
    }
}
