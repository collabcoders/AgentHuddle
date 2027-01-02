import AppKit
import SwiftUI

// MARK: - Manual dragging

/// AppKit layer for the manual window/icon drag: `mouseDown`/`mouseDragged`/`mouseUp` via
/// `NSEvent.mouseLocation` (screen coordinates, correct even while the window itself moves
/// under the pointer), a 3pt click-vs-drag threshold (`PanelPlacement.isDrag`). Never
/// `isMovableByWindowBackground`/`performDrag` — manual only. Tracks the window's TOP-LEFT
/// corner (`setFrameTopLeftPoint`), not its origin: a height change arriving mid-drag (the
/// window surface's own content can resize while open) must never make the window jump, and
/// only the top-left stays meaningful across a height change. A mouse-up that never crossed the
/// threshold is a click (`onClick`); past it, a drag, and `onDragEnded` fires once at mouse-up
/// so positions are saved there and on mode changes, never on every drag event.
final class DragHandleNSView: NSView {
    var onClick: () -> Void = {}
    var onDragEnded: () -> Void = {}
    /// Set from SwiftUI; mirrored onto the real `NSView.toolTip` so it actually shows (the
    /// panel is never key and SwiftUI's own `.help` needs a hit-testable, key-ish view).
    var tooltipText: String? {
        didSet { toolTip = tooltipText }
    }

    private var mouseDownLocation: CGPoint?
    private var windowTopLeftAtMouseDown: CGPoint?
    private var isDragging = false

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        mouseDownLocation = NSEvent.mouseLocation
        windowTopLeftAtMouseDown = window.map { CGPoint(x: $0.frame.minX, y: $0.frame.maxY) }
        isDragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = mouseDownLocation, let topLeftStart = windowTopLeftAtMouseDown, let window else { return }
        let now = NSEvent.mouseLocation
        if !isDragging, PanelPlacement.isDrag(from: start, to: now) { isDragging = true }
        guard isDragging else { return }
        let newTopLeft = CGPoint(x: topLeftStart.x + (now.x - start.x), y: topLeftStart.y + (now.y - start.y))
        window.setFrameTopLeftPoint(newTopLeft)
    }

    override func mouseUp(with event: NSEvent) {
        let wasDragging = isDragging
        mouseDownLocation = nil
        windowTopLeftAtMouseDown = nil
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
    var tooltip: String?

    func makeNSView(context: Context) -> DragHandleNSView {
        let view = DragHandleNSView()
        view.onClick = onClick
        view.onDragEnded = onDragEnded
        view.tooltipText = tooltip
        return view
    }

    func updateNSView(_ nsView: DragHandleNSView, context: Context) {
        nsView.onClick = onClick
        nsView.onDragEnded = onDragEnded
        nsView.tooltipText = tooltip
    }
}

/// `NSVisualEffectView` seam (window background material): `.popover`/`.behindWindow`/`.active`,
/// matching the tray popover's own look. Its PUBLIC `maskImage` (not any private `NSWindow`
/// property) is what actually clips the `.behindWindow` material AND shapes the window's own
/// drop shadow to match — stretchable, cap insets equal to the radius.
struct HuddleVisualEffect: NSViewRepresentable {
    var cornerRadius: CGFloat

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        view.maskImage = Self.maskImage(radius: cornerRadius)
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.maskImage = Self.maskImage(radius: cornerRadius)
    }

    private static func maskImage(radius: CGFloat) -> NSImage {
        let diameter = radius * 2 + 1
        let image = NSImage(size: NSSize(width: diameter, height: diameter), flipped: false) { rect in
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
}

// MARK: - Hosting the content ourselves (AppKit must never size either panel)

/// A plain `NSHostingView`, used as a panel's `contentView` directly — NOT through
/// `NSHostingController`/`preferredContentSize`, so AppKit never resizes the panel behind our
/// own `setFrame` calls; the controller alone decides every frame. `acceptsFirstMouse` true:
/// the panel floats above other apps without activating, so the first click on a row or button
/// (not just the second one, once the app happens to already be frontmost) must still work.
final class HuddleHostingView<Content: View>: NSHostingView<Content> {
    required init(rootView: Content) {
        super.init(rootView: rootView)
    }

    @available(*, unavailable)
    @MainActor required dynamic init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// Otherwise `NSHostingView` reports SwiftUI's own ideal size here and keeps nudging its
    /// window to match it the moment it lays out for real — the exact auto-sizing this whole
    /// file exists to avoid. Reporting "no intrinsic size" leaves every frame decision to this
    /// controller's own `setFrame` calls; `HuddleRoot`'s own content-height reporting (the
    /// `onGeometryChange` that ends up in `contentHeightChanged`) is unaffected — that is
    /// a separate, explicit mechanism, not tied to this property at all.
    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric)
    }
}

// MARK: - The panel itself

/// Borderless, non-activating panel. The window surface can become key (Return/arrows/Esc act
/// on it); the icon surface never does. `canBecomeMain` is always false — neither surface is
/// ever the app's main window.
final class FloatingPanel: NSPanel {
    var allowsKey = true

    override var canBecomeKey: Bool { allowsKey }
    override var canBecomeMain: Bool { false }
}

/// Owns the window panel, the icon panel and the mode; the app delegate only asks it to do
/// things and reads `mode` back — it never touches `NSPanel`/`NSScreen` itself. Every placement
/// decision goes through `PanelPlacement`; this file is the AppKit plumbing around it.
/// `@MainActor`: every AppKit call here, and every closure a notification/drag callback hops
/// through, stays on the main actor.
@MainActor
final class FloatingPanelController: NSObject {
    private let settings: AppSettings
    private let store: HuddleStore
    private var windowPanel: FloatingPanel?
    private var iconPanel: FloatingPanel?
    private var screenObserver: NSObjectProtocol?
    /// The icon's own frame at the moment the window was last expanded from it — nil once
    /// anything has actually moved it since (a real drag, or a fresh break-off), so `minimize`
    /// then computes fresh from wherever the window currently is instead of restoring a stale
    /// position. A height change alone never clears this.
    private var iconFrameAtExpand: CGRect?
    private var lastContentHeight: CGFloat = 400
    /// The window's size and the user-sized flag when a live resize began: a press on an edge
    /// that never changes the size must leave the window fitting its content as before.
    private var liveResizeStart: (size: CGSize, wasUserSized: Bool)?

    static let windowWidth: CGFloat = 340
    static let cornerRadius: CGFloat = 12
    /// The icon panel's real content size (padding, the jump and the badge all included, from
    /// `MascotIcon` itself) — never a guess, so AppKit never has to resize the panel to match.
    static let iconSize = MascotIcon.contentSize

    /// Always `.closed` at init — `HUDDLE_BACKGROUND` never calls `restoreOnLaunch()`, and a
    /// saved `.window`/`.icon` mode with no actual panel built yet would otherwise make a tray
    /// click try to focus/expand nothing. Only `restoreOnLaunch()` reads the saved mode.
    private(set) var mode: PanelMode = .closed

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
        super.init()
    }

    var isWindowFocused: Bool { windowPanel?.isKeyWindow ?? false }
    var isWindowOrIconVisible: Bool { mode == .window || mode == .icon }
    /// The window surface's own window, only while it is actually the current surface — the key
    /// monitor reads this for its first-responder check (keys only act when the window is
    /// expanded and is key).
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

    // MARK: - Break off

    /// Closes the popover and opens the window in the same place on screen the popover had.
    /// Always `popoverFrame` — never a saved position, which is for launch only (`restoreOnLaunch`).
    func openAsWindow(popoverFrame: CGRect) {
        iconFrameAtExpand = nil
        // The popover's height is the right one until the window reports its own (only matters
        // for the fit-to-content path — a user-sized window below ignores it).
        if popoverFrame.height.isFinite, popoverFrame.height > 0 { lastContentHeight = popoverFrame.height }
        syncUserSizedFlag()
        // His size is saved and used everywhere the window opens, including popping back out of
        // the tray after he already resized once — positioned where the popover itself landed.
        if let savedSize = PanelPlacement.validated(settings.windowSize) {
            let frame = PanelPlacement.frame(topLeft: PanelPlacement.topLeft(of: popoverFrame), size: savedSize)
            presentWindow(at: PanelPlacement.clamp(frame, to: screens()))
        } else {
            presentWindow(at: PanelPlacement.clamp(popoverFrame, to: screens()))
        }
    }

    // MARK: - Minimize / expand

    func minimizeWindow() {
        guard let windowPanel else { return }
        let iconFrame = PanelPlacement.minimize(
            windowFrame: windowPanel.frame, iconSize: Self.iconSize, exactIconFrameIfUnmoved: iconFrameAtExpand, screens: screens()
        )
        hidePanel(windowPanel)
        presentIcon(at: iconFrame)
    }

    func expandFromIcon() {
        guard let iconPanel else { return }
        syncUserSizedFlag()
        let windowFrame = PanelPlacement.expand(iconFrame: iconPanel.frame, windowSize: currentWindowSize(), screens: screens())
        iconFrameAtExpand = iconPanel.frame
        hidePanel(iconPanel)
        presentWindow(at: windowFrame)
    }

    func focusWindow() {
        guard let windowPanel else { return }
        makeKeyAndFront(windowPanel)
    }

    // MARK: - Close

    func close() {
        if let windowPanel { hidePanel(windowPanel) }
        if let iconPanel { hidePanel(iconPanel) }
        setMode(.closed)
    }

    // MARK: - Launch / bring to front

    /// `App/AgentHuddleApp.swift` calls this once at launch, reading the SAVED mode directly
    /// (`settings.panelMode`, never `self.mode`, which always starts `.closed`).
    func restoreOnLaunch() {
        switch settings.panelMode {
        case .closed:
            break
        case .window:
            syncUserSizedFlag()
            presentWindow(at: savedWindowFrame().map { PanelPlacement.clamp($0, to: screens()) } ?? defaultWindowFrame())
        case .icon:
            presentIcon(at: savedIconFrame().map { PanelPlacement.clamp($0, to: screens()) } ?? defaultIconFrame())
        }
    }

    // MARK: - Height change (the top edge stays put — fit-to-content mode only)

    /// `HuddleRoot`'s own total content height changed. Ignores anything not finite or <= 0,
    /// and — from the moment Johnny has drag-resized the window once — is ignored outright:
    /// his size wins forever, content changes must never move a user-sized window. The real
    /// `setFrame` always happens on the NEXT main-loop turn (never inside the SwiftUI layout pass
    /// that triggered this), reading `lastContentHeight` fresh at that point so several calls in
    /// a row still only apply once.
    func contentHeightChanged(_ height: CGFloat) {
        guard height.isFinite, height > 0 else { return }
        lastContentHeight = height
        guard !store.windowUserSized else { return }
        scheduleHeightApply()
    }

    private func scheduleHeightApply() {
        DispatchQueue.main.async { [weak self] in self?.applyPendingHeight() }
    }

    private func applyPendingHeight() {
        guard mode == .window, !store.windowUserSized, let windowPanel else { return }
        let height = lastContentHeight
        guard height.isFinite, height > 0 else { return }
        let newFrame = PanelPlacement.heightChanged(currentFrame: windowPanel.frame, newHeight: height, screens: screens())
        guard newFrame != windowPanel.frame else { return }
        windowPanel.setFrame(newFrame, display: true)
        windowPanel.invalidateShadow()
    }

    // MARK: - Dragging (called from the header's / icon's own drag area at mouse-up)

    func windowDidFinishDragging() {
        guard let windowPanel else { return }
        // It may now be on another screen, with another maximum. Only a window too big for that
        // screen is moved and shrunk; any other may hang over an edge, as he left it. The saved
        // size stays what he chose.
        let available = screens()
        if let onScreen = PanelPlacement.screen(for: windowPanel.frame, among: available) {
            windowPanel.maxSize = onScreen.size
            if windowPanel.frame.width > onScreen.width || windowPanel.frame.height > onScreen.height {
                windowPanel.setFrame(PanelPlacement.clamp(windowPanel.frame, to: [onScreen]), display: true)
                windowPanel.invalidateShadow()
            }
        }
        settings.windowTopLeft = PanelPlacement.topLeft(of: windowPanel.frame)
        // A real move invalidates the "didn't move since expand" memory.
        iconFrameAtExpand = nil
    }

    func iconDidFinishDragging() {
        guard let iconPanel else { return }
        settings.iconTopLeft = PanelPlacement.topLeft(of: iconPanel.frame)
    }

    // MARK: - Screen changes

    func reclampToCurrentScreens() {
        let available = screens()
        if let windowPanel, mode == .window {
            // From the saved size, not the shown one: a window a small screen had shrunk gets its
            // own size back on a bigger one.
            let size = store.windowUserSized ? currentWindowSize() : windowPanel.frame.size
            let wanted = PanelPlacement.frame(topLeft: PanelPlacement.topLeft(of: windowPanel.frame), size: size)
            let newFrame = PanelPlacement.clamp(wanted, to: available)
            if let onScreen = PanelPlacement.screen(for: newFrame, among: available) { windowPanel.maxSize = onScreen.size }
            windowPanel.setFrame(newFrame, display: true)
            windowPanel.invalidateShadow()
            settings.windowTopLeft = PanelPlacement.topLeft(of: newFrame)
        }
        if let iconPanel, mode == .icon {
            let newFrame = PanelPlacement.clamp(iconPanel.frame, to: available)
            iconPanel.setFrame(newFrame, display: true)
            settings.iconTopLeft = PanelPlacement.topLeft(of: newFrame)
        }
    }

    // MARK: - Panel construction

    private func presentWindow(at frame: CGRect) {
        let panel = windowPanel ?? makeWindowPanel()
        windowPanel = panel
        if let onScreen = PanelPlacement.screen(for: frame, among: screens()) { panel.maxSize = onScreen.size }
        panel.setFrame(frame, display: false)
        settings.windowTopLeft = PanelPlacement.topLeft(of: frame)
        // The mode flips BEFORE the panel is shown: SwiftUI's first layout pass (triggered by
        // `showPanel` below) can report a content height synchronously, and `contentHeightChanged`
        // only acts while `mode == .window`.
        setMode(.window)
        showPanel(panel)
        makeKeyAndFront(panel)
        // Covers the same first layout pass if it reported a height we haven't applied yet.
        scheduleHeightApply()
    }

    private func presentIcon(at frame: CGRect) {
        let panel = iconPanel ?? makeIconPanel()
        iconPanel = panel
        panel.setFrame(frame, display: false)
        settings.iconTopLeft = PanelPlacement.topLeft(of: frame)
        showPanel(panel)
        setMode(.icon)
    }

    private func makeWindowPanel() -> FloatingPanel {
        let panel = FloatingPanel(
            contentRect: CGRect(x: 0, y: 0, width: Self.windowWidth, height: lastContentHeight),
            styleMask: [.borderless, .nonactivatingPanel, .resizable], backing: .buffered, defer: false
        )
        panel.allowsKey = true
        configureCommon(panel)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.minSize = PanelPlacement.minimumWindowSize
        panel.delegate = self
        let root = HuddleRoot()
            .environmentObject(store)
            .environment(\.huddlePanelSurface, .window)
            // Pinned to the top: a frame that lags the content by one tick (AppKit/SwiftUI
            // never perfectly in lockstep) never shows the content centred in the gap instead.
            // `minHeight: 0` is what makes the pin hold when the window is the SHORTER of the two:
            // without it this frame grows to its content's height and the hosting view centres the
            // overflow, cutting off the header as well as the bottom.
            .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
            .background(HuddleVisualEffect(cornerRadius: Self.cornerRadius))
            .clipShape(RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous))
        let hostingView = HuddleHostingView(rootView: root)
        // The exact property the auto-resize comes from: `NSHostingView` has its own
        // `sizingOptions` (mirroring `NSHostingController`'s), defaulting to auto-fitting its
        // window to SwiftUI's ideal size — `[]` turns that off, leaving every frame decision to
        // this controller's own `setFrame` calls.
        hostingView.sizingOptions = []
        panel.contentView = hostingView
        return panel
    }

    private func makeIconPanel() -> FloatingPanel {
        let panel = FloatingPanel(
            contentRect: CGRect(origin: .zero, size: Self.iconSize),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
        )
        panel.allowsKey = false
        configureCommon(panel)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        // The panel is otherwise fully transparent; without this, a click between the robot's
        // legs (where nothing is drawn) falls straight through to whatever app is underneath.
        panel.ignoresMouseEvents = false
        panel.allowsToolTipsWhenApplicationIsInactive = true
        let content = IconContentView(
            store: store,
            onClick: { [weak self] in self?.expandFromIcon() },
            onDragEnded: { [weak self] in self?.iconDidFinishDragging() }
        )
        let hostingView = HuddleHostingView(rootView: content)
        hostingView.sizingOptions = []
        panel.contentView = hostingView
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

    private func setMode(_ newMode: PanelMode) {
        mode = newMode
        settings.panelMode = newMode
        onModeChanged(newMode)
    }

    private func savedWindowFrame() -> CGRect? {
        settings.windowTopLeft.map { PanelPlacement.frame(topLeft: $0, size: currentWindowSize()) }
    }

    private func savedIconFrame() -> CGRect? {
        settings.iconTopLeft.map { PanelPlacement.frame(topLeft: $0, size: Self.iconSize) }
    }

    private func defaultWindowFrame() -> CGRect {
        let size = currentWindowSize()
        guard let first = screens().first else { return CGRect(x: 0, y: 0, width: size.width, height: size.height) }
        return CGRect(x: first.maxX - size.width - 12, y: first.maxY - size.height - 12, width: size.width, height: size.height)
    }

    private func defaultIconFrame() -> CGRect {
        guard let first = screens().first else { return CGRect(origin: .zero, size: Self.iconSize) }
        return CGRect(x: first.maxX - Self.iconSize.width - 12, y: first.maxY - Self.iconSize.height - 12, width: Self.iconSize.width, height: Self.iconSize.height)
    }

    // MARK: - User-sized window (resizing)

    /// Keeps `store.windowUserSized` in sync with whether a real saved size exists, right before
    /// any call that is about to decide which size to open the window with. Once a live resize
    /// sets it `true` (`windowWillStartLiveResize` below) it is never read from settings again
    /// here — his size wins forever from that moment, even if `settings.windowSize` were somehow
    /// cleared later.
    private func syncUserSizedFlag() {
        if !store.windowUserSized { store.windowUserSized = settings.windowSize != nil }
    }

    /// The size to open/expand the window with: Johnny's own saved size once he has resized
    /// (`store.windowUserSized`), otherwise the fit-to-content size (fixed width, height
    /// following the content, same as before this lane).
    private func currentWindowSize() -> CGSize {
        PanelPlacement.openWindowSize(
            saved: store.windowUserSized ? settings.windowSize : nil,
            fitToContent: CGSize(width: Self.windowWidth, height: lastContentHeight)
        )
    }
}

// MARK: - NSWindowDelegate (live resize)

extension FloatingPanelController: NSWindowDelegate {
    /// The MOMENT a drag-resize starts — not when it ends — his size wins: a plain programmatic
    /// `setFrame` (break-off, minimize/expand, a screen-change reclamp) must never count as a
    /// user resize, only an actual live drag reaches this delegate method at all.
    func windowWillStartLiveResize(_ notification: Notification) {
        guard let panel = notification.object as? NSWindow, panel === windowPanel else { return }
        liveResizeStart = (panel.frame.size, store.windowUserSized)
        store.windowUserSized = true
    }

    /// Saves the size Johnny actually landed on, and — since resizing from the top or left edge
    /// moves the window's own top-left corner — the position too, treating it as a real move for
    /// `iconFrameAtExpand` exactly like a header drag does (`windowDidFinishDragging`).
    func windowDidEndLiveResize(_ notification: Notification) {
        guard let panel = notification.object as? NSWindow, panel === windowPanel else { return }
        let start = liveResizeStart
        liveResizeStart = nil
        if let start, start.size == panel.frame.size {
            store.windowUserSized = start.wasUserSized
            if !start.wasUserSized { scheduleHeightApply() }
            return
        }
        settings.windowSize = PanelPlacement.validated(panel.frame.size)
        settings.windowTopLeft = PanelPlacement.topLeft(of: panel.frame)
        iconFrameAtExpand = nil
        panel.invalidateShadow()
    }
}

/// The icon panel's whole content: the drag/click area IS the backdrop (fully transparent, no
/// window chrome at all), with `MascotIcon` drawn on top of it (never intercepting the
/// click/drag itself, so a click anywhere on the icon expands it and a drag anywhere moves it).
/// Builds its own `HuddleDragArea` fresh every render so the native tool tip always matches the
/// CURRENT mascot's title, not whatever it was when the panel was first built.
private struct IconContentView: View {
    @ObservedObject var store: HuddleStore
    let onClick: () -> Void
    let onDragEnded: () -> Void

    var body: some View {
        let mascot = store.mascot
        return ZStack {
            HuddleDragArea(onClick: onClick, onDragEnded: onDragEnded, tooltip: mascot.title ?? "Agent Huddle")
            MascotIcon(mascot: mascot, color: store.robotColor(for: mascot.agentId ?? "mascot-empty"))
                .allowsHitTesting(false)
        }
        .background(Color.clear)
    }
}
