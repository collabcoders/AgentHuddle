import AppKit

/// Plays the two distinct attention sounds D11 asks for (`AttentionRules.soundToPlay`):
/// `playAttention()` for "needs you", `playFinished()` for "an agent finished" — never the same
/// sound for both, so Johnny can tell them apart without looking. Silent in CI, snapshot
/// rendering and any XCTest run: nothing may play on Johnny's own Mac speakers during a build or
/// a test, matches the same detection `Notifier` uses for its permission prompt.
enum Sound {
    static func playAttention() {
        guard !isSilenced else { return }
        NSSound(named: "Funk")?.play()
    }

    static func playFinished() {
        guard !isSilenced else { return }
        NSSound(named: "Glass")?.play()
    }

    /// True in CI's headless run, snapshot rendering, or an XCTest process.
    static var isSilenced: Bool {
        let env = ProcessInfo.processInfo.environment
        if env["HUDDLE_CI_HEADLESS"] != nil || env["HUDDLE_SNAPSHOT_DIR"] != nil { return true }
        return NSClassFromString("XCTestCase") != nil
    }
}
