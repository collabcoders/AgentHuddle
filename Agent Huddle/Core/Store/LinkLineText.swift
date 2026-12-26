import Foundation

/// The link line shown under the header (D12, round-2 item G) and a row's age text once the
/// feed is stale. Pure text rules both `HuddleRoot` (the line) and list/team/detail rows (age)
/// use.
public enum LinkLineText {
    /// The line's text for a state that needs one; nil for `.connecting`/`.live` (no line shown).
    /// Demo data always says so: its sample projects were mistaken for real ones.
    public static func line(for state: LinkState) -> String? {
        switch state {
        case .signedOut: return "Not signed in"
        case .stale(let since): return "Stale (last update \(ageWords(Date().timeIntervalSince1970 - since)) ago)"
        case .failed(let message): return message
        case .demo: return "Demo team, not your projects"
        case .connecting, .live: return nil
        }
    }

    /// The one button's label next to the line; nil when there is no line.
    public static func buttonLabel(for state: LinkState) -> String? {
        switch state {
        case .signedOut: return "Sign in"
        case .stale, .failed: return "Retry"
        case .demo: return "Settings"
        case .connecting, .live: return nil
        }
    }

    /// A row's age text ("42s old", "3m old", "2h old") once it is older than
    /// `staleAfterSeconds`; nil while it is fresh.
    public static func rowAge(updatedAt: Double, now: Double, staleAfterSeconds: Double = 30) -> String? {
        let age = now - updatedAt
        guard age > staleAfterSeconds else { return nil }
        return "\(ageWords(age)) old"
    }

    private static func ageWords(_ seconds: Double) -> String {
        let s = max(0, Int(seconds))
        if s < 60 { return "\(s)s" }
        if s < 3600 { return "\(s / 60)m" }
        return "\(s / 3600)h"
    }
}

/// Whether the panel body should hint there's more to scroll (round-2 defect 17): the old
/// panel just cut the last row off mid-text with no hint once content was taller than the
/// visible area.
public enum OverflowRules {
    public static func showsFade(contentHeight: Double, maxHeight: Double) -> Bool {
        contentHeight > maxHeight
    }
}
