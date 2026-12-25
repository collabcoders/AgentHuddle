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
}
