import SwiftUI

/// One top-level row: a project/PM (D4/D5). Shows the PM's robot, title, status line
/// (`RowText.groupStatus`), progress, and — when any member has an open request — that
/// request's card inline, so nothing is hidden behind a click (D4). List lane owns this file.
struct GroupRow: View {
    @EnvironmentObject var store: HuddleStore
    let group: HuddleGroup
    @State private var hovering = false
    /// Snapshot of the group's last-known focused request, kept around for the 2s an answer
    /// outcome shows on the row after the request itself is removed from the feed (brief:
    /// "else the outcome label … in lime for its 2 s") — `HuddleStore.answerOutcomes` is keyed
    /// by request id, so losing the request object loses the lookup key too.
    @State private var lastRequest: HuddleRequest?

    private var visibleAgents: [HuddleAgent] { store.visibleAgents(in: group) }
    private var pm: HuddleAgent? { visibleAgents.first }
    private var requestingAgent: HuddleAgent? { visibleAgents.first { !$0.requests.isEmpty } }
    private var focusedRequest: HuddleRequest? { requestingAgent.flatMap { store.focusedRequest(for: $0) } }
    private var trackedRequest: HuddleRequest? { focusedRequest ?? lastRequest }
    private var outcomeLabel: String? {
        guard let request = trackedRequest, case .sent(let label)? = store.answerOutcome(for: request) else { return nil }
        return label
    }
    private var status: (text: String, tone: RowText.StatusTone) {
        RowText.groupStatus(pm: pm, askingAgent: requestingAgent, outcomeLabel: outcomeLabel)
    }
    private var isAsking: Bool { requestingAgent != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                RobotAvatar(
                    color: store.robotColor(for: pm?.id ?? group.id), size: 26,
                    active: pm?.state == .working,
                    dim: requestingAgent == nil && pm?.state != .working
                )
                VStack(alignment: .leading, spacing: 2) {
                    // brief item 2: the count used to sit ~60pt after the title because the
                    // title itself carried the icon-reserving trailing space — so the count
                    // floated in that gap like a stray digit. The count now sits directly after
                    // the title; the icon space is reserved once, at the end of the whole line,
                    // after everything (`Spacer` + the HStack's own trailing padding below) —
                    // and a long title truncates first since it's the only flexible view here
                    // (the count/age stay `fixedSize`, never shrinking or being pushed around).
                    HStack(spacing: 6) {
                        Text(group.title)
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(1)
                        Text(RowText.memberCountBadge(group))
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color.huddleDim)
                            .fixedSize()
                        if let age = store.staleAge {
                            Text(age)
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(Color.huddleFaint)
                                .fixedSize()
                        }
                        Spacer(minLength: 0)
                    }
                    // brief: icons are always visible now, not only on hover — reserve their
                    // width once, at the end of the line, instead of on the title itself.
                    .padding(.trailing, rowIconColumnWidth)
                    Text(status.text)
                        .font(.system(size: 11.5, weight: status.tone == .normal ? .regular : .medium))
                        .foregroundStyle(rowStatusColor(status.tone))
                        .lineLimit(1)
                    if let pm, !store.compact {
                        RowProgressBar(
                            agent: pm,
                            suppressStateWord: RowText.groupBarRepeatsStateWord(pm: pm, askingAgent: requestingAgent, outcomeLabel: outcomeLabel)
                        )
                        .padding(.top, 4)
                        // PM review (follow-up item 1): the bar must stop before the icon
                        // column too, as in frame 6 — not just the title line above it. This
                        // also removes the X-touching-the-bar crowding on the short failed/idle
                        // rows, since the bar no longer extends under where the icon sits.
                        .padding(.trailing, rowIconColumnWidth)
                    }
                }
            }
            .overlay(alignment: .topTrailing) {
                // brief item 3 (frame 6): arrow above, X below — stacked, not side by side.
                VStack(alignment: .trailing, spacing: 2) {
                    IconButton(symbol: "arrow.up.forward", help: "Jump to Slack") { if let pm { store.jump(to: pm) } }
                    CrossOffButton { store.dismiss(group) }
                }
                .offset(x: 4, y: -4)
            }
            // brief item 3: "The name of the asking member belongs above its card, below the
            // row" — moved out of the top of the VStack (which pushed the icon overlay's
            // effective top corner down) to sit between the row and the request card.
            if let requestingAgent, requestingAgent.id != pm?.id {
                Text(requestingAgent.title)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Color.huddleLime)
            }
            if let requestingAgent, let request = focusedRequest {
                RequestCard(request: request, agent: requestingAgent)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(hovering ? Color.huddleCardHover : Color.huddleCard))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(isAsking ? Color.huddleLime.opacity(0.75) : Color.huddleStroke, lineWidth: 1)
        )
        // brief: "Lime outline and soft glow on the asking row, in the list and on the team screen."
        .shadow(color: isAsking ? Color.huddleLime.opacity(0.18) : .clear, radius: 8)
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onTapGesture { openRow() }
        .onHover { hovering = $0 }
        // brief item 1: `initial: true` so a request that is ALREADY open the moment this row
        // mounts (not merely one that opens later, while the row is alive) still gets captured
        // into `lastRequest` — otherwise, if it is answered and removed before any OTHER change
        // happens to `requestingAgent`, "Allowed ✓" never has anything to look up.
        .onChange(of: requestingAgent, initial: true) { _, newAgent in
            if let newAgent, let request = store.focusedRequest(for: newAgent) { lastRequest = request }
        }
    }

    // brief: "A single-member group opens its agent directly; others open the team screen."
    private func openRow() {
        if RowText.groupTapOpensAgentDirectly(memberCount: visibleAgents.count), let only = visibleAgents.first {
            store.openAgent(only)
        } else {
            store.openGroup(group)
        }
    }
}

/// Colour for a row's status-line tone, shared by `GroupRow` and the team screen's `AgentRow`
/// (`TeamScreen.swift`, same module, same lane).
func rowStatusColor(_ tone: RowText.StatusTone) -> Color {
    switch tone {
    case .lime: return Color.huddleLime
    case .failed: return Color.red.opacity(0.75)
    case .normal: return Color.huddleDim
    }
}

/// Round-2 PM review (follow-up): the icons are stacked now (one column, not two side by side —
/// item 3's fix), so the old `44pt` reserve (sized for two 22pt icons side by side) over-reserves
/// and cuts long titles/bars too early. A stacked `IconButton`/`CrossOffButton` (`Components.swift`)
/// is 22pt wide and bleeds 4pt past the row's trailing edge via the icon overlay's
/// `.offset(x: 4, ...)` below, so the real clearance content needs is 22 - 4 = 18pt. Shared by
/// the title line AND the progress bar in both `GroupRow` and the team screen's `AgentRow`
/// (`TeamScreen.swift`) so both stop at the same edge, matching frame 6 (the bar stops just
/// short of the icon column there — ours ran the full width under it, which is also why the X
/// touched the bar on the short failed/idle rows).
let rowIconColumnWidth: CGFloat = 18

/// The X (video frame 12: hovering it shows a red `Close` pill) — a small composite over the
/// shared `IconButton`, since `Components.swift` is frozen and has no pill variant. Shared by
/// the group row and the team screen's member row.
struct CrossOffButton: View {
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 4) {
            if hovering {
                Text("Close")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.red.opacity(0.85)))
                    .transition(.opacity)
            }
            IconButton(symbol: "xmark", help: "Cross off", action: action)
        }
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.1), value: hovering)
    }
}

/// Local stand-in for the shared `ProgressRow` when it would repeat the row's own state word
/// already shown on its status line (brief: "never show the state word twice, left and
/// right") — also where `failed` gets a muted red bar, distinct from `idle`'s muted grey
/// (`Components.swift` is frozen: this tints its own `ProgressBar`/`IndeterminateBar` from the
/// outside rather than editing it). Any row with real numeric/percent progress, or a custom
/// `.working` step line, keeps the shared `ProgressRow` unchanged — `suppressStateWord` is
/// false there (`RowText.barRepeatsStateWord`).
struct RowProgressBar: View {
    let agent: HuddleAgent
    var suppressStateWord: Bool

    var body: some View {
        if suppressStateWord {
            switch agent.state {
            case .needsPermission, .asksQuestion:
                IndeterminateBar()
            case .failed:
                // `colorMultiply` on the frozen `ProgressBar`'s own low-alpha grey fill read as
                // plain grey in CI's snapshot (too faint to tell from `.idle`) — paint a visible
                // muted-red capsule over it instead so `.failed` reads distinctly.
                ProgressBar(fraction: 1, muted: true)
                    .overlay(Capsule().fill(Color.red.opacity(0.45)))
            case .done, .idle, .working:
                ProgressBar(fraction: 1, muted: true)
            }
        } else {
            ProgressRow(agent: agent)
        }
    }
}
