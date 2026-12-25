import Foundation

/// macOS notification fallback when the panel can't show itself (D11, `AttentionRules`). No-op
/// stub: the shell lane wires the real `UNUserNotificationCenter` (categories, actions,
/// permission request); this pins the call shape the app delegate uses.
final class Notifier {
    private let store: HuddleStore
    private let openAgent: (String) -> Void

    init(store: HuddleStore, openAgent: @escaping (String) -> Void) {
        self.store = store
        self.openAgent = openAgent
    }

    func notify(_ request: HuddleRequest) {
        // no-op stub
    }

    func removeAnswered() {
        // no-op stub
    }
}
