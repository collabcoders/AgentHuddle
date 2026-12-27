import AppKit
import SwiftUI

// MARK: - Manual dragging (W3/W5)

/// AppKit layer for the manual window/icon drag: `mouseDown`/`mouseDragged`/`mouseUp` via
/// `NSEvent.mouseLocation` (screen coordinates, correct even while the window itself moves
/// under the pointer), a 3pt click-vs-drag threshold (`PanelPlacement.isDrag`). Never
/// `isMovableByWindowBackground`/`performDrag` — the spec is explicit: manual only. A mouse-up
/// that never crossed the threshold is a click (`onClick`); past it, a drag, and `onDragEnded`
/// fires once at mouse-up so positions are saved there and on mode changes, never on every
/// drag event.
final class DragHandleNSView: NSView {
    var onClick: () -> Void = {}
    var onDragEnded: () -> Void = {}

    private var mouseDownLocation: CGPoint?
    private var windowOriginAtMouseDown: CGPoint?
    private var isDragging = false

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        mouseDownLocation = NSEvent.mouseLocation
        windowOriginAtMouseDown = window?.frame.origin
        isDragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = mouseDownLocation, let originStart = windowOriginAtMouseDown, let window else { return }
        let now = NSEvent.mouseLocation
        if !isDragging, PanelPlacement.isDrag(from: start, to: now) { isDragging = true }
        guard isDragging else { return }
        window.setFrameOrigin(CGPoint(x: originStart.x + (now.x - start.x), y: originStart.y + (now.y - start.y)))
    }

    override func mouseUp(with event: NSEvent) {
        let wasDragging = isDragging
        mouseDownLocation = nil
        windowOriginAtMouseDown = nil
        isDragging = false
        if wasDragging { onDragEnded() } else { onClick() }
    }
}

/// SwiftUI seam onto `DragHandleNSView`: used as a `.background` behind a header's buttons in
/// window mode (scoped to just that header, never the whole window — rows, buttons, text
/// fields and scrolling below it must keep working), and as the icon's own whole content view.
struct HuddleDragArea: NSViewRepresentable {
    var onClick: () -> Void = {}
    var onDragEnded: () -> Void = {}

    func makeNSView(context: Context) -> DragHandleNSView {
        let view = DragHandleNSView()
        view.onClick = onClick
        view.onDragEnded = onDragEnded
        return view
    }

    func updateNSView(_ nsView: DragHandleNSView, context: Context) {
        nsView.onClick = onClick
        nsView.onDragEnded = onDragEnded
    }
}

/// `NSVisualEffectView` seam (window background material, W2): `.popover`/`.behindWindow`/
/// `.active`, matching the tray popover's own look.
struct HuddleVisualEffect: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

// MARK: - The panel itself (W2/W5)

/// Borderless, non-activating panel. The window surface can become key (Return/arrows/Esc act
/// on it); the icon surface never does. `canBecomeMain` is always false — neither surface is
/// ever the app's main window.
final class FloatingPanel: NSPanel {
    var allowsKey = true

    override var canBecomeKey: Bool { allowsKey }
    override var canBecomeMain: Bool { false }
}

/// Owns the window panel, the icon panel and the mode (W1-W10); the app delegate only asks it
/// to do things and reads `mode` back — it never touches `NSPanel`/`NSScreen` itself. Every
/// placement decision goes through `PanelPlacement`; this file is the AppKit plumbing around it.
/// `@MainActor`: every AppKit call here, and every closure a notification/drag callback hops
/// through, stays on the main actor.
@MainActor
final class FloatingPanelController {
    private let settings: AppSettings
    private let store: HuddleStore
    private var windowPanel: FloatingPanel?
    private var iconPanel: FloatingPanel?
    private var screenObserver: NSObjectProtocol?
    /// The window/icon frame pair remembered at the moment the window was last expanded FROM
    /// the icon — `PanelPlacement.minimize`'s "restore exactly where it was" case.
    private var expandedFrom: (windowFrame: CGRect, iconFrame: CGRect)?
    private var lastContentHeight: CGFloat = 400
    private var isApplyingHeight = false

    static let windowWidth: CGFloat = 340
    static let cornerRadius: CGFloat = 12
    static let iconSize = CGSize(width: 44, height: 44)

    private(set) var mode: PanelMode

    /// Every AppKit side effect is a settable closure so a test can inject a no-op and never put
    /// a real window on screen, take focus, or touch `UserDefaults.standard`.
    var showPanel: (NSPanel) -> Void = { $0.orderFrontRegardless() }
    var hidePanel: (NSPanel) -> Void = { $0.orderOut(nil) }
    var makeKeyAndFront: (NSPanel) -> Void = { PanelFocus.focusWindow($0) }
    var screens: () -> [CGRect] = { NSScreen.screens.map(\.visibleFrame) }
    /// Called whenever `mode` changes, so the app delegate can keep its own state (e.g. the
    /// status item) in sync without polling.
    var onModeChanged: (PanelMode) -> Void = { _ in }

    init(settings: AppSettings, store: HuddleStore) {
        self.settings = settings
        self.store = store
        self.mode = settings.panelMode
    }

    var isWindowFocused: Bool { windowPanel?.isKeyWindow ?? false }
    var isWindowOrIconVisible: Bool { mode == .window || mode == .icon }
    /// The window surface's own window, only while it is actually the current surface — the key
    /// monitor reads this for its first-responder check (W8: "keys only act when the window is
    /// expanded and is key").
    var keyEventWindow: NSWindow? { mode == .window ? windowPanel : nil }
    /// Test-only introspection (`FloatingPanelControllerTests`): the real panels this controller
    /// built, without ever putting them on screen (`showPanel`/`hidePanel`/`makeKeyAndFront` are
    /// no-ops in a test).
    var currentWindowPanel: NSPanel? { windowPanel }
    var currentIconPanel: NSPanel? { iconPanel }

    func startObservingScreenChanges() {
        guard screenObserver == nil else { return }
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.reclampToCurrentScreens() }
        }
    }

    deinit {
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
    }

    // MARK: - Break off (W1)

    /// Closes the popover and opens the window in the same place on screen the popover had.
    func openAsWindow(popoverFrame: CGRect) {
        let frame = savedWindowFrame() ?? popoverFrame
        presentWindow(at: PanelPlacement.clamp(frame, to: screens()))
    }

    // MARK: - Minimize / expand (W5)

    func minimizeWindow() {
        guard let windowPanel else { return }
        let iconFrame = PanelPlacement.minimize(
            windowFrame: windowPanel.frame, iconSize: Self.iconSize, expandedFrom: expandedFrom, screens: screens()
        )
        hidePanel(windowPanel)
        presentIcon(at: iconFrame)
    }

    func expandFromIcon() {
        guard let iconPanel else { return }
        let windowSize = CGSize(width: Self.windowWidth, height: lastContentHeight)
        let windowFrame = PanelPlacement.expand(iconFrame: iconPanel.frame, windowSize: windowSize, screens: screens())
        expandedFrom = (windowFrame: windowFrame, iconFrame: iconPanel.frame)
        hidePanel(iconPanel)
        presentWindow(at: windowFrame)
    }

    func focusWindow() {
        guard let windowPanel else { return }
        makeKeyAndFront(windowPanel)
    }

    // MARK: - Close (W7)

    func close() {
        if let windowPanel { hidePanel(windowPanel) }
        if let iconPanel { hidePanel(iconPanel) }
        setMode(.closed)
    }

    // MARK: - Launch (W10) / bring to front (W8)

    /// `App/AgentHuddleApp.swift` calls this once at launch for `.window`/`.icon` modes
    /// (`.closed`/the tray popover is its own existing path, unchanged).
    func restoreOnLaunch() {
        switch mode {
        case .closed:
            break
        case .window:
            presentWindow(at: savedWindowFrame().map { PanelPlacement.clamp($0, to: screens()) } ?? defaultWindowFrame())
        case .icon:
            presentIcon(at: savedIconFrame().map { PanelPlacement.clamp($0, to: screens()) } ?? defaultIconFrame())
        }
    }

    // MARK: - Height change (W2: the top edge stays put)

    /// `HuddleRoot`'s own content height changed (`preferredContentSize`); re-applies the
    /// window's frame so AppKit's automatic resizing never moves the top edge, and guards
    /// against the resize loop a naive `setFrame` inside this same callback would cause.
    func contentHeightChanged(_ height: CGFloat) {
        lastContentHeight = height
        guard mode == .window, let windowPanel, !isApplyingHeight else { return }
        isApplyingHeight = true
        defer { isApplyingHeight = false }
        let newFrame = PanelPlacement.heightChanged(currentFrame: windowPanel.frame, newHeight: height, screens: screens())
        guard newFrame != windowPanel.frame else { return }
        windowPanel.setFrame(newFrame, display: true)
        windowPanel.invalidateShadow()
    }

    // MARK: - Dragging (called from the header's / icon's own drag area at mouse-up)

    func windowDidFinishDragging() {
        guard let windowPanel else { return }
        settings.windowTopLeft = PanelPlacement.topLeft(of: windowPanel.frame)
    }

    func iconDidFinishDragging() {
        guard let iconPanel else { return }
        settings.iconTopLeft = PanelPlacement.topLeft(of: iconPanel.frame)
    }

    // MARK: - Screen changes

    private func reclampToCurrentScreens() {
        let available = screens()
        if let windowPanel, mode == .window {
            windowPanel.setFrame(PanelPlacement.clamp(windowPanel.frame, to: available), display: true)
        }
        if let iconPanel, mode == .icon {
            iconPanel.setFrame(PanelPlacement.clamp(iconPanel.frame, to: available), display: true)
        }
    }

    // MARK: - Panel construction

    private func presentWindow(at frame: CGRect) {
        let panel = windowPanel ?? makeWindowPanel()
        windowPanel = panel
        panel.setFrame(frame, display: false)
        showPanel(panel)
        makeKeyAndFront(panel)
        setMode(.window)
    }

    private func presentIcon(at frame: CGRect) {
        let panel = iconPanel ?? makeIconPanel()
        iconPanel = panel
        panel.setFrame(frame, display: false)
        showPanel(panel)
        setMode(.icon)
    }

    private func makeWindowPanel() -> FloatingPanel {
        let panel = FloatingPanel(
            contentRect: CGRect(x: 0, y: 0, width: Self.windowWidth, height: lastContentHeight),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
        )
        panel.allowsKey = true
        configureCommon(panel)
        applyRoundedCorners(panel)
        let root = HuddleRoot()
            .environmentObject(store)
            .environment(\.huddlePanelSurface, .window)
            .background(HuddleVisualEffect())
            .clipShape(RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous))
        let host = NSHostingController(rootView: root)
        host.sizingOptions = .preferredContentSize
        panel.contentViewController = host
        return panel
    }

    private func makeIconPanel() -> FloatingPanel {
        let panel = FloatingPanel(
            contentRect: CGRect(x: 0, y: 0, width: Self.iconSize.width, height: Self.iconSize.height),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
        )
        panel.allowsKey = false
        configureCommon(panel)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        let dragArea = HuddleDragArea(
            onClick: { [weak self] in self?.expandFromIcon() },
            onDragEnded: { [weak self] in self?.iconDidFinishDragging() }
        )
        let content = IconContentView(store: store, dragArea: dragArea)
        let host = NSHostingController(rootView: content)
        host.sizingOptions = .preferredContentSize
        panel.contentViewController = host
        return panel
    }

    private func configureCommon(_ panel: FloatingPanel) {
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.isMovableByWindowBackground = false
    }

    /// Real rounded corners via `maskImage` (undocumented, long-standing `NSWindow` KVC
    /// property on older SDKs — no public header) so the window's own drop shadow follows the
    /// rounded shape instead of the window's actual rectangular frame. Guarded by `responds(to:)`
    /// because newer SDKs may not expose it at all (`setValue(forKey:)` would otherwise throw
    /// `NSUnknownKeyException`) — the panel still gets its clear background and
    /// `clipShape`-rounded SwiftUI content either way, just without the shadow following the
    /// corners on an SDK where the property is gone. `contentHeightChanged` calls
    /// `invalidateShadow()` after every size change, same as when this succeeds.
    private func applyRoundedCorners(_ panel: FloatingPanel) {
        panel.isOpaque = false
        panel.backgroundColor = .clear
        let maskImageSelector = NSSelectorFromString("setMaskImage:")
        guard panel.responds(to: maskImageSelector) else { return }
        let radius = Self.cornerRadius
        let diameter = radius * 2 + 1
        let mask = NSImage(size: NSSize(width: diameter, height: diameter), flipped: false) { rect in
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        mask.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        mask.resizingMode = .stretch
        panel.setValue(mask, forKey: "maskImage")
    }

    private func setMode(_ newMode: PanelMode) {
        mode = newMode
        settings.panelMode = newMode
        onModeChanged(newMode)
    }

    private func savedWindowFrame() -> CGRect? {
        settings.windowTopLeft.map { PanelPlacement.frame(topLeft: $0, size: CGSize(width: Self.windowWidth, height: lastContentHeight)) }
    }

    private func savedIconFrame() -> CGRect? {
        settings.iconTopLeft.map { PanelPlacement.frame(topLeft: $0, size: Self.iconSize) }
    }

    private func defaultWindowFrame() -> CGRect {
        guard let first = screens().first else { return CGRect(x: 0, y: 0, width: Self.windowWidth, height: lastContentHeight) }
        return CGRect(x: first.maxX - Self.windowWidth - 12, y: first.maxY - lastContentHeight - 12, width: Self.windowWidth, height: lastContentHeight)
    }

    private func defaultIconFrame() -> CGRect {
        guard let first = screens().first else { return CGRect(origin: .zero, size: Self.iconSize) }
        return CGRect(x: first.maxX - Self.iconSize.width - 12, y: first.maxY - Self.iconSize.height - 12, width: Self.iconSize.width, height: Self.iconSize.height)
    }
}

/// The icon panel's whole content: the drag/click area IS the backdrop (fully transparent, no
/// window chrome at all — W5), with `MascotIcon` drawn on top of it (never intercepting the
/// click/drag itself, so a click anywhere on the icon expands it and a drag anywhere moves it).
private struct IconContentView: View {
    @ObservedObject var store: HuddleStore
    let dragArea: HuddleDragArea

    var body: some View {
        ZStack {
            dragArea
            MascotIcon(mascot: store.mascot, color: store.robotColor(for: store.mascot.agentId ?? "mascot-empty"))
                .allowsHitTesting(false)
        }
        .background(Color.clear)
    }
}
