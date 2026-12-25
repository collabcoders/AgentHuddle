import Foundation

/// Pure poll-interval choice for the feed loop (round-2 item B.1): tighter while Johnny is
/// actually looking at the panel.
public enum PollingRules {
    public static func intervalSeconds(panelOpen: Bool) -> Double {
        panelOpen ? 3 : 10
    }
}

/// Conformed by the feed lane's own "not signed in" error case and (via an `App/AgentHuddleApp.swift`
/// extension, round-2 defect 6) `SessionControllerError.notSignedIn`, so `HuddleStore.poll()` can
/// map either straight to `LinkState.signedOut` without depending on either lane's error type.
public protocol SignedOutError: Error {}
