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

/// Round-2 item 3 (wire brief): `is SignedOutError` alone never matched a feed error —
/// `FeedClientError` (feed lane's own file) deliberately does NOT conform to `SignedOutError`
/// (its doc comment: "this file does not know that protocol and must not reference it"), so its
/// own `.signedOut` case needs to be recognised explicitly. Board contract: lane `auth` will add
/// `FeedClientError.isSignedOut`; until that merge, this matches the `.signedOut` case directly.
public enum LinkStateErrorRules {
    public static func isSignedOut(_ error: Error) -> Bool {
        if error is SignedOutError { return true }
        if let feedError = error as? FeedClientError, feedError == .signedOut { return true }
        return false
    }
}
