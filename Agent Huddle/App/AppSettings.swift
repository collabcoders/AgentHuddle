import Foundation

/// Persisted app settings (round-2 item A): `UserDefaults`-backed, an injectable suite so CI and
/// snapshots never touch Johnny's real defaults. `demoMode` defaults TRUE until a dashboard URL
/// is saved — `Tools/run-app.sh` opened the app with no `HUDDLE_DEMO` set and `HuddleStore.init`
/// then started `signedOut` with an empty feed (PM review: "RUN_LOCAL.md says the opposite").
/// `HUDDLE_DEMO` still wins over this when set (`DemoTeam.envVariant`).
final class AppSettings {
    private let defaults: UserDefaults

    private enum Key {
        static let demoMode = "huddle.demoMode"
        static let dashboardURL = "huddle.dashboardURL"
        static let soundOn = "huddle.soundOn"
        static let compact = "huddle.compact"
        static let dismissed = "huddle.dismissed"
    }

    init(suite: UserDefaults = .standard) {
        self.defaults = suite
    }

    /// True until a dashboard URL is saved, or whenever explicitly set. `HUDDLE_DEMO` always
    /// wins over this (checked by the caller, `HuddleStore.init`, via `DemoTeam.envVariant`).
    var demoMode: Bool {
        get {
            if defaults.object(forKey: Key.demoMode) == nil { return dashboardURL.isEmpty }
            return defaults.bool(forKey: Key.demoMode)
        }
        set { defaults.set(newValue, forKey: Key.demoMode) }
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
