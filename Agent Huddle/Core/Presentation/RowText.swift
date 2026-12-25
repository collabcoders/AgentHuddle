import Foundation

/// Pure text for list/team rows (list lane owns this file).
public enum RowText {
    /// The subtitle shown under a row's title: the open request kind if any, else status line.
    public static func subtitle(for agent: HuddleAgent) -> String {
        if let request = agent.requests.first {
            return request.kind == .question ? "Asks a question" : "Needs permission"
        }
        if agent.state == .done { return "Done · waiting for you" }
        if agent.state == .failed { return "Failed" }
        return agent.statusLine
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
