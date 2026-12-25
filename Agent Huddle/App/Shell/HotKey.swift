import Carbon.HIToolbox
import Foundation

/// Global ⌃⌥A hotkey that opens/closes the panel (D2). Real Carbon `RegisterEventHotKey` call,
/// unregistered in `deinit`. If another app already owns the combination, registration fails and
/// `isRegistered` stays false — the app keeps running (menu-bar click still works), it never
/// crashes.
final class HotKey {
    /// True once `RegisterEventHotKey` (and the event handler install before it) succeeded.
    /// False when the combination is already owned by another app, or for any other reason the
    /// Carbon calls failed — callers must not assume ⌃⌥A actually works.
    private(set) var isRegistered = false

    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private let action: () -> Void

    init(keyCode: Int, modifiers: Int, action: @escaping () -> Void) {
        self.action = action

        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let context = Unmanaged.passUnretained(self).toOpaque()
        let installStatus = InstallEventHandler(GetApplicationEventTarget(), { _, _, userData in
            guard let userData else { return noErr }
            Unmanaged<HotKey>.fromOpaque(userData).takeUnretainedValue().action()
            return noErr
        }, 1, &eventType, context, &handlerRef)
        guard installStatus == noErr else { return }

        let id = EventHotKeyID(signature: OSType(0x4855_4444), id: 1)
        let registerStatus = RegisterEventHotKey(UInt32(keyCode), UInt32(modifiers), id, GetApplicationEventTarget(), 0, &hotKeyRef)
        isRegistered = registerStatus == noErr && hotKeyRef != nil
        if !isRegistered {
            // Registration failed (most likely another app already owns ⌃⌥A): leave no handler
            // installed behind us so this object has zero side effects when it isn't working.
            if let handlerRef { RemoveEventHandler(handlerRef) }
            handlerRef = nil
        }
    }

    deinit {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        if let handlerRef { RemoveEventHandler(handlerRef) }
    }
}
