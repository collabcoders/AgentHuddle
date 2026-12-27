import SwiftUI

/// The team screen (D4): header with back chevron, then PM first and each member as a row.
/// List lane owns this file.
struct TeamHeader: View {
    @EnvironmentObject var store: HuddleStore
    @Environment(\.huddlePanelSurface) private var surface
    let group: HuddleGroup?

    var body: some View {
        HStack(spacing: 6) {
            IconButton(symbol: "chevron.left", help: "Back") { store.back() }
            Text(group?.title ?? "Team").font(.system(size: 13, weight: .semibold)).lineLimit(1).allowsHitTesting(false)
            Spacer().allowsHitTesting(false)
            HeaderControls()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 9)
        .background(surface == .window ? AnyView(HuddleDragArea(onDragEnded: { store.windowDragEnded() })) : AnyView(EmptyView()))
    }
}

struct TeamScreen: View {
    @EnvironmentObject var store: HuddleStore
    let group: HuddleGroup

    var body: some View {
        VStack(spacing: 6) {
            // B.4: crossed-off members are hidden here too, not just on the top-level list.
            ForEach(store.visibleAgents(in: group), id: \.id) { agent in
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
    @State private var lastRequest: HuddleRequest?

    private var request: HuddleRequest? { store.focusedRequest(for: agent) }
    private var trackedRequest: HuddleRequest? { request ?? lastRequest }
    private var outcomeLabel: String? {
        guard let trackedRequest, case .sent(let label)? = store.answerOutcome(for: trackedRequest) else { return nil }
        return label
    }
    private var status: (text: String, tone: RowText.StatusTone) {
        RowText.memberStatus(for: agent, outcomeLabel: outcomeLabel)
    }
    private var isAsking: Bool { request != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                RobotAvatar(color: store.robotColor(for: agent.id), size: 26, active: agent.state == .working, dim: agent.requests.isEmpty && agent.state != .working)
                VStack(alignment: .leading, spacing: 2) {
                    // brief item 2 (same fix as `GroupRow`): reserve the icon space once, at the
                    // end of the line, rather than on the title itself.
                    HStack(spacing: 6) {
                        Text(agent.title)
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(1)
                        if let age = store.staleAge {
                            Text(age).font(.system(size: 9.5, weight: .medium)).foregroundStyle(Color.huddleFaint)
                                .fixedSize()
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.trailing, rowIconColumnWidth)
                    Text(status.text)
                        .font(.system(size: 11.5, weight: status.tone == .normal ? .regular : .medium))
                        .foregroundStyle(rowStatusColor(status.tone))
                        .lineLimit(1)
                    if !store.compact {
                        RowProgressBar(agent: agent, suppressStateWord: RowText.memberBarRepeatsStateWord(agent, outcomeLabel: outcomeLabel))
                            .padding(.top, 4)
                            // PM review (follow-up item 1): same fix as `GroupRow` — the bar
                            // stops before the icon column too.
                            .padding(.trailing, rowIconColumnWidth)
                    }
                }
            }
            .overlay(alignment: .topTrailing) {
                // brief item 3 (frame 6): arrow above, X below — stacked, not side by side.
                VStack(alignment: .trailing, spacing: 2) {
                    IconButton(symbol: "arrow.up.forward", help: "Jump to Slack") { store.jump(to: agent) }
                    CrossOffButton { store.dismiss(agent) }
                }
                .offset(x: 4, y: -4)
            }
            if let request {
                RequestCard(request: request, agent: agent)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(hovering ? Color.huddleCardHover : Color.huddleCard))
        .overlay(
            // Round-2 item E: the inline card's lime outline on team (and detail) too, not
            // only the top-level list.
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(isAsking ? Color.huddleLime.opacity(0.75) : Color.huddleStroke, lineWidth: 1)
        )
        // brief: "Lime outline and soft glow on the asking row … on the team screen."
        .shadow(color: isAsking ? Color.huddleLime.opacity(0.18) : .clear, radius: 8)
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onTapGesture { store.openAgent(agent) }
        .onHover { hovering = $0 }
        // brief item 1: see `GroupRow`'s identical fix — `initial: true` captures a request
        // that is already open the moment this row mounts.
        .onChange(of: request, initial: true) { _, newRequest in
            if let newRequest { lastRequest = newRequest }
        }
    }
}
