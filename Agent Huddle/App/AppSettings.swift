import Foundation

/// Persisted app settings (round-2 item A): `UserDefaults`-backed, an injectable suite so CI and
/// snapshots never touch Johnny's real defaults. The demo-vs-real decision (`HuddleStore
/// .resetFeedForCurrentConnection`) is: `HUDDLE_DEMO` env var first, then "no dashboard URL
/// saved yet" or the explicit `showDemoOverride` switch below, else real. `Tools/run-app.sh`
/// opened the app with no `HUDDLE_DEMO` set and no URL ever saved, so it always lands on the
/// demo team on a first run (PM review: "RUN_LOCAL.md says the opposite").
final class AppSettings {
    private let defaults: UserDefaults

    private enum Key {
        /// Legacy: `SessionController.signOut()` and `dashboardURL`'s own setter below still
        /// write this (so neither of those call sites, which core doesn't own, need to change),
        /// but nothing reads it for the demo decision any more. Round-2 defect 8: the OLD
        /// `demoMode` read of this flag meant signing out (an automatic side effect, not a
        /// deliberate choice) silently flipped an app with a saved dashboard URL back into
        /// showing the demo team — "the signed-out state for a saved URL", never demo, is what
        /// the PM actually wants there. `showDemoOverride` below is the real, deliberate switch.
        static let demoMode = "huddle.demoMode"
        static let demoOverride = "huddle.demoOverride"
        static let dashboardURL = "huddle.dashboardURL"
        static let soundOn = "huddle.soundOn"
        static let compact = "huddle.compact"
        static let dismissed = "huddle.dismissed"
    }

    init(suite: UserDefaults = .standard) {
        self.defaults = suite
    }

    /// Legacy flag, kept only so existing writers (`SessionController.signOut()`,
    /// `dashboardURL`'s setter) don't need to change; no longer read anywhere (see `Key.demoMode`
    /// above and `showDemoOverride` below).
    var demoMode: Bool {
        get { defaults.bool(forKey: Key.demoMode) }
        set { defaults.set(newValue, forKey: Key.demoMode) }
    }

    /// The real, user-driven "Show demo team" switch (round-2: auth lane's need, swarm board
    /// 14:57:27 — "a 'Show demo team' switch in Settings that works both directions even after a
    /// URL is saved"). `HuddleStore.demoMode` is the seam other lanes use; this is its storage.
    /// Deliberately separate from the legacy `demoMode` key above: that one gets silently forced
    /// true by `SessionController.signOut()`, which must never have this effect (defect 8).
    var showDemoOverride: Bool {
        get { defaults.bool(forKey: Key.demoOverride) }
        set { defaults.set(newValue, forKey: Key.demoOverride) }
    }

    var dashboardURL: String {
        get { defaults.string(forKey: Key.dashboardURL) ?? "" }
        set {
            defaults.set(newValue, forKey: Key.dashboardURL)
            if !newValue.isEmpty { defaults.set(false, forKey: Key.demoMode) }
        }
    }

    var soundOn: Bool {
        get { defaults.object(forKey: Key.soundOn) == nil ? true : defaults.bool(forKey: Key.soundOn) }
        set { defaults.set(newValue, forKey: Key.soundOn) }
    }

    var compact: Bool {
        get { defaults.bool(forKey: Key.compact) }
        set { defaults.set(newValue, forKey: Key.compact) }
    }

    /// id (group or agent) -> epoch seconds crossed off (round-2 item B.4). A plist-compatible
    /// `[String: Double]`, so `UserDefaults` stores it natively — no JSON encoding needed.
    var dismissed: [String: Double] {
        get { (defaults.dictionary(forKey: Key.dismissed) as? [String: Double]) ?? [:] }
        set { defaults.set(newValue, forKey: Key.dismissed) }
    }

    /// A throwaway suite CI/snapshots use so they never read or write Johnny's real defaults
    /// (round-2 item A).
    static func throwawaySuite() -> UserDefaults {
        UserDefaults(suiteName: "huddle-throwaway-\(UUID().uuidString)") ?? .standard
    }
}
