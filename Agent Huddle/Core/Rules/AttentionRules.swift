import Foundation

/// Pure decisions about when the panel should grab Johnny's attention (shell lane owns this
/// file): opening itself, playing which sound, withdrawing stale notifications, or falling back
/// to a notification (D11). `App/Shell/{Sound,Notifier}.swift` call these instead of deciding
/// anything themselves, so the actual decisions are unit-tested without AppKit/UserNotifications.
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

    /// Which single sound (if any) to play for everything `FeedDiff` found in ONE poll — called
    /// once per poll, never once per event, so several new requests or several finished agents
    /// arriving together still play at most one sound. "Needs you" always wins over "finished"
    /// when both happened in the same poll (a waiting question matters more than a done agent).
    /// Nil when sound is off or nothing happened.
    public static func soundToPlay(newRequestCount: Int, finishedAgentCount: Int, soundOn: Bool) -> AttentionSound? {
        guard soundOn else { return nil }
        if newRequestCount > 0 { return .needsYou }
        if finishedAgentCount > 0 { return .finished }
        return nil
    }

    /// At most this many characters of a permission request's command ever reach a notification
    /// body — the full command never does (D11/security: Johnny must see the whole command in
    /// the app itself before acting, never approve blind from a notification banner).
    public static let maxNotificationBodyCharacters = 80

    /// The text a notification shows for this request: the clarify prompt's own `question` for
    /// `.question` (not a command, shown in full), the redacted command `summary` truncated for
    /// `.permission`/`.unknown` (both carry a command-shaped summary).
    public static func notificationBody(for request: HuddleRequest) -> String {
        switch request.kind {
        case .question:
            return request.question ?? request.summary
        case .permission, .unknown:
            return truncatedCommand(request.summary)
        }
    }

    public static func truncatedCommand(_ text: String) -> String {
        text.count > maxNotificationBodyCharacters ? String(text.prefix(maxNotificationBodyCharacters)) : text
    }

    /// Delivered notification ids that no longer match an open request, so `Notifier.removeAnswered`
    /// withdraws exactly those. Empty input (nothing posted yet) always yields empty output —
    /// `Notifier` uses that to skip touching the notification center entirely when it has posted
    /// nothing.
    public static func idsToWithdraw(delivered: Set<String>, stillOpenRequestIds: Set<String>) -> Set<String> {
        delivered.subtracting(stillOpenRequestIds)
    }
}

/// The two distinct system sounds D11 asks for (`Sound.playAttention`/`Sound.playFinished`).
public enum AttentionSound: Equatable, Sendable {
    case needsYou
    case finished
}
