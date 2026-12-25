import Foundation

/// Where "back" goes from an agent's detail screen (round-2 item B.5): to its team screen,
/// unless that group has only one member — a single-member group has no team screen worth
/// showing, so back goes straight to the list.
public enum NavigationRules {
    public static func backFromAgentGoesToList(groupMemberCount: Int) -> Bool {
        groupMemberCount <= 1
    }
}
