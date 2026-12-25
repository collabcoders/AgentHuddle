import Foundation

/// Plays the attention sound (D11, `AttentionRules.shouldPlaySound`). No-op stub: the shell
/// lane adds the real `NSSound` playback; this pins where the app delegate calls it from.
enum Sound {
    static func playAttention() {
        // no-op stub
    }
}
