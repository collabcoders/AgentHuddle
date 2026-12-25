import Foundation

/// Pure poll-interval choice for the feed loop (round-2 item B.1): tighter while Johnny is
/// actually looking at the panel.
public enum PollingRules {
    public static func intervalSeconds(panelOpen: Bool) -> Double {
        panelOpen ? 3 : 10
    }
}
