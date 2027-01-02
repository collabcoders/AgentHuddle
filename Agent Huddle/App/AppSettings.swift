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
        static let panelMode = "huddle.panelMode"
        static let windowTopLeftX = "huddle.windowTopLeft.x"
        static let windowTopLeftY = "huddle.windowTopLeft.y"
        static let iconTopLeftX = "huddle.iconTopLeft.x"
        static let iconTopLeftY = "huddle.iconTopLeft.y"
        static let windowSizeWidth = "huddle.windowSize.width"
        static let windowSizeHeight = "huddle.windowSize.height"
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

    // MARK: - Floating window: mode and positions, plain plist values.

    /// An unknown or missing stored value reads as `.closed` (`PanelMode.from(stored:)`).
    var panelMode: PanelMode {
        get { PanelMode.from(stored: defaults.string(forKey: Key.panelMode)) }
        set { defaults.set(newValue.rawValue, forKey: Key.panelMode) }
    }

    var windowTopLeft: CGPoint? {
        get { point(xKey: Key.windowTopLeftX, yKey: Key.windowTopLeftY) }
        set { setPoint(newValue, xKey: Key.windowTopLeftX, yKey: Key.windowTopLeftY) }
    }

    var iconTopLeft: CGPoint? {
        get { point(xKey: Key.iconTopLeftX, yKey: Key.iconTopLeftY) }
        set { setPoint(newValue, xKey: Key.iconTopLeftX, yKey: Key.iconTopLeftY) }
    }

    /// Johnny's own window size, once he has drag-resized it at least once — nil until then, or
    /// if a stored value is corrupt/below `PanelPlacement.minimumWindowSize` (both read as "never
    /// resized", same safety the points above already get from `PanelPlacement.validated`).
    var windowSize: CGSize? {
        get { size(widthKey: Key.windowSizeWidth, heightKey: Key.windowSizeHeight) }
        set { setSize(newValue, widthKey: Key.windowSizeWidth, heightKey: Key.windowSizeHeight) }
    }

    /// Missing (never saved yet) or non-finite (`PanelPlacement.validated` — a corrupt plist
    /// write, or a NaN that slipped through somehow) both read as nil, never a bogus point.
    private func point(xKey: String, yKey: String) -> CGPoint? {
        guard defaults.object(forKey: xKey) != nil, defaults.object(forKey: yKey) != nil else { return nil }
        return PanelPlacement.validated(CGPoint(x: defaults.double(forKey: xKey), y: defaults.double(forKey: yKey)))
    }

    private func setPoint(_ point: CGPoint?, xKey: String, yKey: String) {
        guard let point = PanelPlacement.validated(point) else {
            defaults.removeObject(forKey: xKey)
            defaults.removeObject(forKey: yKey)
            return
        }
        defaults.set(Double(point.x), forKey: xKey)
        defaults.set(Double(point.y), forKey: yKey)
    }

    private func size(widthKey: String, heightKey: String) -> CGSize? {
        guard defaults.object(forKey: widthKey) != nil, defaults.object(forKey: heightKey) != nil else { return nil }
        return PanelPlacement.validated(CGSize(width: defaults.double(forKey: widthKey), height: defaults.double(forKey: heightKey)))
    }

    private func setSize(_ size: CGSize?, widthKey: String, heightKey: String) {
        guard let size = PanelPlacement.validated(size) else {
            defaults.removeObject(forKey: widthKey)
            defaults.removeObject(forKey: heightKey)
            return
        }
        defaults.set(Double(size.width), forKey: widthKey)
        defaults.set(Double(size.height), forKey: heightKey)
    }
}
