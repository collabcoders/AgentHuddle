import Foundation

/// Pure decisions about when the panel should grab Johnny's attention (shell lane owns this
/// file): opening itself, playing a sound, or falling back to a notification (D11).
public enum AttentionRules {
    /// True when any agent in the feed has an open request.
    public static func needsAttention(_ feed: HuddleFeed) -> Bool {
        feed.groups.contains { group in group.agents.contains { !$0.requests.isEmpty } }
    }

    /// True only on the rising edge (not previously needing attention, now does) so a sound
    /// never replays on every poll while a request is still waiting.
    public static func shouldPlaySound(previouslyNeeded: Bool, nowNeeds: Bool, soundOn: Bool) -> Bool {
        soundOn && !previouslyNeeded && nowNeeds
    }

    /// True when the panel can't show itself (full-screen app in front) so a macOS notification
    /// should carry the attention instead.
    public static func shouldNotify(menuBarVisible: Bool, nowNeeds: Bool) -> Bool {
        nowNeeds && !menuBarVisible
    }
}
