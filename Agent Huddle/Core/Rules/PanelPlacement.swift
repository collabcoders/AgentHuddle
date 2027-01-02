import Foundation

/// Where the panel is: one place at a time. Persisted via `AppSettings.panelMode`.
public enum PanelMode: String, Equatable, Sendable {
    case closed
    case window
    case icon

    /// An unknown or missing stored value reads as `.closed`.
    public static func from(stored raw: String?) -> PanelMode {
        raw.flatMap(PanelMode.init(rawValue:)) ?? .closed
    }
}

/// Pure placement math for the floating window/icon, over plain `CGRect`/`CGPoint`/`CGSize`
/// (CoreGraphics types bridged through Foundation, so this compiles on Linux too) — no AppKit,
/// no `NSScreen`. `App/Shell/FloatingPanel.swift` supplies real screen frames and calls these
/// instead of doing any of this math itself.
public enum PanelPlacement {
    // MARK: - Screens

    /// The screen (by its own `visibleFrame`) `frame` belongs to: the one with the largest
    /// overlap area; when it overlaps none, the screen whose center is nearest `frame`'s own
    /// center. An empty `screens` list, or a non-finite `frame`, returns nil.
    public static func screen(for frame: CGRect, among screens: [CGRect]) -> CGRect? {
        guard !screens.isEmpty, isFinite(frame) else { return nil }
        var bestArea: CGFloat = 0
        var bestScreen: CGRect?
        for candidate in screens {
            let overlap = frame.intersection(candidate)
            let area = overlap.isNull ? 0 : overlap.width * overlap.height
            if area > bestArea {
                bestArea = area
                bestScreen = candidate
            }
        }
        if let bestScreen { return bestScreen }
        let center = CGPoint(x: frame.midX, y: frame.midY)
        return screens.min { distance(center, centerOf($0)) < distance(center, centerOf($1)) }
    }

    // MARK: - Clamping

    /// `frame` moved fully onto the screen `screen(for:among:)` picks for it, never larger than
    /// that screen. An empty `screens` list, or a non-finite `frame`, returns `frame` unchanged.
    public static func clamp(_ frame: CGRect, to screens: [CGRect]) -> CGRect {
        guard !screens.isEmpty, isFinite(frame) else { return frame }
        guard let target = screen(for: frame, among: screens) else { return frame }
        let width = min(frame.width, target.width)
        let height = min(frame.height, target.height)
        let x = clampValue(frame.origin.x, min: target.minX, max: target.maxX - width)
        let y = clampValue(frame.origin.y, min: target.minY, max: target.maxY - height)
        return CGRect(x: x, y: y, width: width, height: height)
    }

    // MARK: - Mode transitions

    /// Minimize: the icon's top-right corner takes the window's own top-right corner — UNLESS
    /// `exactIconFrameIfUnmoved` is given (the controller clears it the moment the window
    /// actually moves, so this is never a stale/approximate match), in which case the icon goes
    /// back to exactly that frame instead (so it does not creep across repeated open/minimize
    /// cycles, or when only the window's HEIGHT changed, near a screen edge). Either way,
    /// clamped onto a screen.
    public static func minimize(
        windowFrame: CGRect, iconSize: CGSize,
        exactIconFrameIfUnmoved: CGRect?,
        screens: [CGRect]
    ) -> CGRect {
        guard isFinite(windowFrame) else { return clamp(CGRect(origin: .zero, size: iconSize), to: screens) }
        if let exactIconFrameIfUnmoved {
            return clamp(exactIconFrameIfUnmoved, to: screens)
        }
        let topRight = CGPoint(x: windowFrame.maxX, y: windowFrame.maxY)
        let icon = CGRect(x: topRight.x - iconSize.width, y: topRight.y - iconSize.height, width: iconSize.width, height: iconSize.height)
        return clamp(icon, to: screens)
    }

    /// Expand: the window's top-right corner takes the icon's own top-right corner, clamped to
    /// the `visibleFrame` of the screen the icon is ON (not whichever screen the resulting
    /// window frame would otherwise best overlap).
    public static func expand(iconFrame: CGRect, windowSize: CGSize, screens: [CGRect]) -> CGRect {
        guard isFinite(iconFrame) else { return clamp(CGRect(origin: .zero, size: windowSize), to: screens) }
        let topRight = CGPoint(x: iconFrame.maxX, y: iconFrame.maxY)
        let window = CGRect(x: topRight.x - windowSize.width, y: topRight.y - windowSize.height, width: windowSize.width, height: windowSize.height)
        guard let iconScreen = screen(for: iconFrame, among: screens) else { return clamp(window, to: screens) }
        return clamp(window, to: [iconScreen])
    }

    /// Height change: keeps the top-left corner; if the new bottom edge would leave the screen
    /// `currentFrame` is on, the whole frame is shifted up (its top moves too) just enough that
    /// the bottom sits back on that screen's own bottom edge.
    public static func heightChanged(currentFrame: CGRect, newHeight: CGFloat, screens: [CGRect]) -> CGRect {
        guard isFinite(currentFrame), newHeight.isFinite else { return currentFrame }
        let topY = currentFrame.maxY
        var result = CGRect(x: currentFrame.minX, y: topY - newHeight, width: currentFrame.width, height: newHeight)
        if let onScreen = screen(for: currentFrame, among: screens), result.minY < onScreen.minY {
            result.origin.y = onScreen.minY
        }
        return result
    }

    // MARK: - Resizing (window-resize lane)

    /// Smallest the floating window is ever allowed, in either dimension. `FloatingPanel`
    /// enforces this live (`NSWindow.minSize`); this is also the floor a saved size must clear
    /// to count as real (`validated(_:minimum:)` below). Every current header (list, team,
    /// detail with 4 robots, settings) fits at 300 wide without truncation or a fixed-width
    /// element overflowing it (`DetailHeader`'s `ViewThatFits` already falls back to a
    /// horizontal scroll for the robots row before that would happen), so 300 needs no widening.
    public static let minimumWindowSize = CGSize(width: 300, height: 180)

    /// A saved user window size: nil when missing, non-finite, or below `minimum` — the caller
    /// then falls back to fitting the content, exactly as if Johnny had never resized at all.
    /// The maximum (the screen's own `visibleFrame`) is enforced separately by `clamp(_:to:)`,
    /// which already shrinks an oversized frame to whatever screen it lands on without ever
    /// mutating the value that was asked for (so a small screen clamps what is SHOWN, never the
    /// saved size itself).
    public static func validated(_ size: CGSize?, minimum: CGSize = minimumWindowSize) -> CGSize? {
        guard let size, size.width.isFinite, size.height.isFinite,
              size.width >= minimum.width, size.height >= minimum.height else { return nil }
        return size
    }

    /// Which size to open the window with: Johnny's own saved size once he has resized at least
    /// once (validated — never a corrupt or sub-minimum value), otherwise `fitToContent` (the
    /// popover-style size: fixed width, height following the content up to its own cap).
    public static func openWindowSize(saved: CGSize?, fitToContent: CGSize) -> CGSize {
        validated(saved) ?? fitToContent
    }

    // MARK: - Frame <-> top-left (AppSettings only ever persists the top-left corner)

    public static func frame(topLeft: CGPoint, size: CGSize) -> CGRect {
        CGRect(x: topLeft.x, y: topLeft.y - size.height, width: size.width, height: size.height)
    }

    public static func topLeft(of frame: CGRect) -> CGPoint {
        CGPoint(x: frame.minX, y: frame.maxY)
    }

    // MARK: - Dragging

    /// Mouse-up without ever moving past `threshold` points (in either axis) from the mouse-down
    /// location is a click, not a drag.
    public static func isDrag(from start: CGPoint, to current: CGPoint, threshold: CGFloat = 3) -> Bool {
        abs(current.x - start.x) > threshold || abs(current.y - start.y) > threshold
    }

    // MARK: - Validating saved values

    /// `nil` for a missing point, or one carrying a non-finite coordinate — `AppSettings
    /// .windowTopLeft`/`iconTopLeft` route every read through this.
    public static func validated(_ point: CGPoint?) -> CGPoint? {
        guard let point, point.x.isFinite, point.y.isFinite else { return nil }
        return point
    }

    // MARK: - Decisions (hot key, tray click, Esc, launch) — pure, so Linux tests them too.

    /// What bringing the panel to the front does (tray icon click, reopening the app, clicking
    /// a notification — same outcome for all three): `.closed` opens the tray popover (unchanged,
    /// decided by the caller the same way it is today); `.icon` expands to the window; `.window`
    /// just brings the already-visible window to the front (no mode change).
    public enum BringToFrontAction: Equatable, Sendable {
        case openPopover
        case expandFromIcon
        case focusWindow
    }

    public static func bringToFrontAction(mode: PanelMode) -> BringToFrontAction {
        switch mode {
        case .closed: return .openPopover
        case .icon: return .expandFromIcon
        case .window: return .focusWindow
        }
    }

    /// ⌃⌥A: the same as `bringToFrontAction`, EXCEPT a window that already has keyboard focus
    /// minimizes instead of merely refocusing itself (today's popover equivalent of "open but
    /// unfocused gets focus, open and focused closes").
    public enum HotKeyAction: Equatable, Sendable {
        case openPopover
        case expandFromIcon
        case focusWindow
        case minimizeWindow
    }

    public static func hotKeyAction(mode: PanelMode, windowIsFocused: Bool) -> HotKeyAction {
        if mode == .window, windowIsFocused { return .minimizeWindow }
        switch bringToFrontAction(mode: mode) {
        case .openPopover: return .openPopover
        case .expandFromIcon: return .expandFromIcon
        case .focusWindow: return .focusWindow
        }
    }

    /// Esc inside the panel: in `.window` mode it minimizes (instead of the popover's own
    /// close); every other mode is unaffected by this function (the popover's existing Esc
    /// behaviour is unchanged, and `.icon`/`.closed` have no text view to receive a key event at
    /// all). The "a text field with text in it keeps Esc" exception is still the caller's own
    /// first-responder check, same as today — this only says what Esc DOES once it is not
    /// swallowed by a field.
    public static func escMinimizesWindow(mode: PanelMode) -> Bool {
        mode == .window
    }

    /// What a normal launch shows: `opensPanel == false` (`HUDDLE_BACKGROUND`) always shows
    /// nothing, regardless of the saved mode. Otherwise the app reopens exactly how it was left:
    /// the tray popover, the window, or the icon.
    public enum LaunchAction: Equatable, Sendable {
        case showNothing
        case openPopover
        case showWindow
        case showIcon
    }

    public static func launchAction(mode: PanelMode, opensPanel: Bool) -> LaunchAction {
        guard opensPanel else { return .showNothing }
        switch mode {
        case .closed: return .openPopover
        case .window: return .showWindow
        case .icon: return .showIcon
        }
    }

    /// `NSPopoverDelegate.popoverDidClose` fires right after `breakOffToWindow`'s own
    /// `performClose` (the popover closing itself is how the break-off works) — by then the
    /// window (or icon) is already the active surface, and must keep polling at the fast
    /// (panel-open) rate. Only an ACTUAL close (mode is `.closed`) should halt it.
    public static func popoverDidCloseShouldHaltPolling(mode: PanelMode) -> Bool {
        mode == .closed
    }

    // MARK: - Private helpers

    private static func isFinite(_ rect: CGRect) -> Bool {
        rect.origin.x.isFinite && rect.origin.y.isFinite && rect.width.isFinite && rect.height.isFinite
    }

    private static func clampValue(_ value: CGFloat, min lower: CGFloat, max upper: CGFloat) -> CGFloat {
        // `upper` can be below `lower` when the target screen is smaller than the frame in that
        // axis; favor the lower bound (pinned to the screen's own near edge) rather than NaN.
        guard upper >= lower else { return lower }
        return Swift.max(lower, Swift.min(value, upper))
    }

    private static func centerOf(_ rect: CGRect) -> CGPoint {
        CGPoint(x: rect.midX, y: rect.midY)
    }

    private static func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = a.x - b.x
        let dy = a.y - b.y
        return (dx * dx + dy * dy).squareRoot()
    }
}
