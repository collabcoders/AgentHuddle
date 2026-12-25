import Foundation

/// Pure text for list/team rows (list lane owns this file).
public enum RowText {
    /// The subtitle shown under a row's title: lower case, video-verbatim via `StatusText`
    /// (`Core/Presentation/StatusText.swift`, round-2 item E) — the one place list and detail
    /// share so the two screens can never disagree.
    public static func subtitle(for agent: HuddleAgent) -> String {
        StatusText.subtitle(for: agent)
    }

    /// The group row's own subtitle: its PM's subtitle (PM is first per the `HuddleGroup` contract).
    public static func groupSubtitle(for group: HuddleGroup) -> String {
        guard let pm = group.agents.first else { return "" }
        return subtitle(for: pm)
    }

    /// The small member-count badge text on a group row.
    public static func memberCountBadge(_ group: HuddleGroup) -> String {
        "\(group.agents.count)"
    }

    /// Tone to colour a row's status line with.
    public enum StatusTone: Equatable {
        case lime
        case failed
        case normal
    }

    /// A GROUP row's status line (list-full.md "Status line order"): the asking member's own
    /// state in lime — never the PM's step while someone else asks (the bug the brief calls
    /// out) — else a just-sent answer outcome in lime (`HuddleStore.answerOutcomes`, cleared by
    /// the store itself after its 2s), else the PM's own step, shown muted red when the PM
    /// itself has failed (distinct from idle/done, which stay `.normal`).
    public static func groupStatus(pm: HuddleAgent?, askingAgent: HuddleAgent?, outcomeLabel: String?) -> (text: String, tone: StatusTone) {
        if let askingAgent { return (subtitle(for: askingAgent), .lime) }
        if let outcomeLabel { return (outcomeLabel, .lime) }
        guard let pm else { return ("", .normal) }
        return (subtitle(for: pm), pm.state == .failed ? .failed : .normal)
    }

    /// A MEMBER row's status line (team screen): its own open request in lime, else a just-sent
    /// outcome in lime, else its own state, muted red when failed.
    public static func memberStatus(for agent: HuddleAgent, outcomeLabel: String?) -> (text: String, tone: StatusTone) {
        if !agent.requests.isEmpty { return (subtitle(for: agent), .lime) }
        if let outcomeLabel { return (outcomeLabel, .lime) }
        return (subtitle(for: agent), agent.state == .failed ? .failed : .normal)
    }

    /// True when `agent`'s own generic state word is exactly what its subtitle line already
    /// shows for it — the bar must not repeat it (brief: "never show the state word twice, left
    /// and right"). False whenever the bar would show real numeric/percent progress instead of
    /// a generic word, or a custom `.working` step line.
    public static func barRepeatsStateWord(_ agent: HuddleAgent) -> Bool {
        guard agent.progress?.displayString == nil else { return false }
        switch agent.state {
        case .failed, .idle, .done, .needsPermission, .asksQuestion: return true
        case .working: return false
        }
    }

    /// Whether a GROUP row's progress bar (always the PM's) would repeat the group's own status
    /// line: only when that line is actually showing the PM's own state (no asking member, no
    /// outcome overriding it).
    public static func groupBarRepeatsStateWord(pm: HuddleAgent?, askingAgent: HuddleAgent?, outcomeLabel: String?) -> Bool {
        guard askingAgent == nil, outcomeLabel == nil, let pm else { return false }
        return barRepeatsStateWord(pm)
    }

    /// Whether a MEMBER row's progress bar would repeat its own status line.
    public static func memberBarRepeatsStateWord(_ agent: HuddleAgent, outcomeLabel: String?) -> Bool {
        guard outcomeLabel == nil else { return false }
        return barRepeatsStateWord(agent)
    }

    /// True when tapping a group row should open its single member directly instead of the team
    /// screen (brief: "a single-member group opens its agent directly").
    public static func groupTapOpensAgentDirectly(memberCount: Int) -> Bool {
        memberCount == 1
    }

    /// The header dot lights lime while any agent anywhere in the feed is `.working` (MIT
    /// `anyBusy`) — not merely while something needs Johnny (that is `AttentionRules.needsAttention`,
    /// shell lane's own concept).
    public static func anyBusy(_ feed: HuddleFeed) -> Bool {
        feed.groups.contains { group in group.agents.contains { $0.state == .working } }
    }
}
