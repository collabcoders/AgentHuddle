import SwiftUI

/// One top-level row: a project/PM (D4/D5). Shows the PM's robot, title, subtitle
/// (`RowText.groupSubtitle`), progress, and — when any member has an open request — that
/// request's card inline, so nothing is hidden behind a click (D4). List lane owns this file.
struct GroupRow: View {
    @EnvironmentObject var store: HuddleStore
    let group: HuddleGroup
    @State private var hovering = false

    private var visibleAgents: [HuddleAgent] { store.visibleAgents(in: group) }
    private var pm: HuddleAgent? { visibleAgents.first }
    private var requestingAgent: HuddleAgent? { visibleAgents.first { !$0.requests.isEmpty } }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                RobotAvatar(
                    color: store.robotColor(for: pm?.id ?? group.id), size: 26,
                    active: pm?.state == .working,
                    dim: requestingAgent == nil && pm?.state != .working
                )
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(group.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                        Text(RowText.memberCountBadge(group))
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color.huddleDim)
                        if let pm, let age = LinkLineText.rowAge(updatedAt: pm.updatedAt, now: store.currentTime) {
                            Text(age)
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(Color.huddleFaint)
                        }
                    }
                    Text(RowText.groupSubtitle(for: group))
                        .font(.system(size: 11.5, weight: requestingAgent == nil ? .regular : .medium))
                        .foregroundStyle(requestingAgent == nil ? Color.huddleDim : Color.huddleLime)
                        .lineLimit(1)
                    if let pm, !store.compact {
                        ProgressRow(agent: pm).padding(.top, 4)
                    }
                }
            }
            .overlay(alignment: .topTrailing) {
                HStack(spacing: 0) {
                    IconButton(symbol: "arrow.up.forward", help: "Jump to Slack") { if let pm { store.jump(to: pm) } }
                    IconButton(symbol: "xmark", help: "Cross off") { store.dismiss(group) }
                }
                .offset(x: 4, y: -4)
                .opacity(hovering ? 1 : 0)
            }
            if let requestingAgent, let request = store.focusedRequest(for: requestingAgent) {
                RequestCard(request: request, agent: requestingAgent)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(hovering ? Color.huddleCardHover : Color.huddleCard))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(requestingAgent == nil ? Color.huddleStroke : Color.huddleLime.opacity(0.75), lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onTapGesture { store.openGroup(group) }
        .onHover { hovering = $0 }
    }
}
