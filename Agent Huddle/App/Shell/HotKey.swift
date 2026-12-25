import Foundation

/// Global ⌃⌥A hotkey that opens/closes the panel (D2). No-op stub: the shell lane registers
/// the real Carbon `RegisterEventHotKey` call; this pins the init/deinit shape the app delegate
/// uses.
final class HotKey {
    private let action: () -> Void

    init(keyCode: Int, modifiers: Int, action: @escaping () -> Void) {
        self.action = action
    }

    deinit {}
}
