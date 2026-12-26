import AppKit

/// Where the panel hangs from: the menu-bar icon, or, when macOS isn't showing that icon (behind
/// the notch, a full menu bar, switched off in System Settings), an invisible window in the
/// top-right corner. Without the second one a hidden icon meant no visible app at all.
@MainActor
final class PanelAnchor {
    private var cornerWindow: NSWindow?

    func show(_ popover: NSPopover, from button: NSStatusBarButton?) {
        if let button, isShowing(button) {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            if popover.isShown { return }
        }
        showInCorner(popover)
    }

    /// Call when the popover has closed.
    func release() {
        cornerWindow?.orderOut(nil)
        cornerWindow = nil
    }

    private func isShowing(_ button: NSStatusBarButton) -> Bool {
        guard let window = button.window, window.isVisible, window.occlusionState.contains(.visible),
              let screen = NSScreen.screens.first(where: { $0.frame.intersects(window.frame) }) else { return false }
        // On a notched screen the menu bar is only the two strips beside the notch.
        guard let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea else { return true }
        let middle = window.frame.midX
        return middle <= left.maxX || middle >= right.minX
    }

    private func showInCorner(_ popover: NSPopover) {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        release()
        let area = screen.visibleFrame
        let window = NSWindow(
            contentRect: NSRect(x: area.maxX - 220, y: area.maxY - 1, width: 20, height: 1),
            styleMask: .borderless, backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.level = .statusBar
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.orderFrontRegardless()
        cornerWindow = window
        guard let view = window.contentView else { return }
        popover.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
    }
}
