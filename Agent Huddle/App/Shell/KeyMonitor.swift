import AppKit

/// Local key-down monitor while the panel is focused (shell lane owns this file; proven idiom
/// from the MIT reference's `main.swift`). `handler` returns true to swallow the event.
/// `start` is idempotent (a second call while already running is a no-op, never installs a
/// second monitor); `stop` removes it and is safe to call when not running.
final class KeyMonitor {
    private var monitor: Any?

    func start(handler: @escaping (NSEvent) -> Bool) {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            handler(event) ? nil : event
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    deinit {
        if let monitor { NSEvent.removeMonitor(monitor) }
    }
}
