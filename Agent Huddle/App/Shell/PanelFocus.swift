import AppKit

/// Gives the popover's window keyboard focus without stealing focus from the app in front any
/// longer than necessary (D2: "never takes keyboard focus from the app in front" outside the
/// moment the panel itself is open). Shell lane owns this file.
enum PanelFocus {
    static func focus(_ popover: NSPopover) {
        NSApp.activate()
        guard let window = popover.contentViewController?.view.window else { return }
        window.makeKey()
        DispatchQueue.main.async { window.makeFirstResponder(nil) }
    }
}
