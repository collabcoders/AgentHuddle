#if canImport(HuddleCore)
// Linux: `FloatingPanelController` is AppKit, never compiled into the `HuddleCore` package —
// this suite only runs via Xcode on macOS, same split as `SnapshotRunnerTests`.
#else
import AppKit
import SwiftUI
import XCTest
@testable import Agent_Huddle

/// Every controller here is given no-op `showPanel`/`hidePanel`/`makeKeyAndFront` closures so
/// tests never put a window on screen, take focus, or touch `UserDefaults.standard`, and a
/// fixed fake `screens()` — real `NSPanel` objects are still created (so panel-property
/// assertions are meaningful), just never ordered on screen.
@MainActor
final class FloatingPanelControllerTests: XCTestCase {
    private let oneScreen = [CGRect(x: 0, y: 0, width: 1440, height: 900)]

    private func makeController(store: HuddleStore? = nil) -> FloatingPanelController {
        let settings = AppSettings(suite: AppSettings.throwawaySuite())
        let realStore = store ?? HuddleStore(settings: settings)
        let controller = FloatingPanelController(settings: settings, store: realStore)
        controller.showPanel = { _ in }
        controller.hidePanel = { _ in }
        controller.makeKeyAndFront = { _ in }
        controller.screens = { [weak self] in self?.oneScreen ?? [] }
        return controller
    }

    func testStartsClosed() {
        XCTAssertEqual(makeController().mode, .closed)
    }

    /// A saved `.window`/`.icon` mode (e.g. `HUDDLE_BACKGROUND`, which never calls
    /// `restoreOnLaunch()`) must never leave the controller thinking a panel already exists —
    /// a tray click would then try to focus/expand nothing.
    func testControllerAlwaysStartsClosedRegardlessOfTheSavedMode() {
        let settings = AppSettings(suite: AppSettings.throwawaySuite())
        settings.panelMode = .window
        let store = HuddleStore(settings: settings)
        let controller = FloatingPanelController(settings: settings, store: store)
        XCTAssertEqual(controller.mode, .closed)
        XCTAssertEqual(PanelPlacement.bringToFrontAction(mode: controller.mode), .openPopover)
    }

    func testRestoreOnLaunchBuildsTheSavedWindowMode() {
        let settings = AppSettings(suite: AppSettings.throwawaySuite())
        settings.panelMode = .window
        let store = HuddleStore(settings: settings)
        let controller = FloatingPanelController(settings: settings, store: store)
        controller.showPanel = { _ in }
        controller.hidePanel = { _ in }
        controller.makeKeyAndFront = { _ in }
        controller.screens = { self.oneScreen }
        controller.restoreOnLaunch()
        XCTAssertEqual(controller.mode, .window)
        XCTAssertNotNil(controller.currentWindowPanel)
    }

    func testRestoreOnLaunchBuildsTheSavedIconMode() {
        let settings = AppSettings(suite: AppSettings.throwawaySuite())
        settings.panelMode = .icon
        let store = HuddleStore(settings: settings)
        let controller = FloatingPanelController(settings: settings, store: store)
        controller.showPanel = { _ in }
        controller.hidePanel = { _ in }
        controller.makeKeyAndFront = { _ in }
        controller.screens = { self.oneScreen }
        controller.restoreOnLaunch()
        XCTAssertEqual(controller.mode, .icon)
        XCTAssertNotNil(controller.currentIconPanel)
    }

    func testClosingAlwaysSavesClosed() {
        let settings = AppSettings(suite: AppSettings.throwawaySuite())
        let store = HuddleStore(settings: settings)
        let controller = FloatingPanelController(settings: settings, store: store)
        controller.showPanel = { _ in }
        controller.hidePanel = { _ in }
        controller.makeKeyAndFront = { _ in }
        controller.screens = { self.oneScreen }
        controller.openAsWindow(popoverFrame: CGRect(x: 100, y: 100, width: 340, height: 400))
        controller.close()
        XCTAssertEqual(settings.panelMode, .closed)
    }

    func testOpenAsWindowSetsModeWindowAndBuildsARealPanel() {
        let controller = makeController()
        controller.openAsWindow(popoverFrame: CGRect(x: 100, y: 100, width: 340, height: 400))
        XCTAssertEqual(controller.mode, .window)
        let panel = controller.currentWindowPanel
        XCTAssertNotNil(panel)
        XCTAssertEqual(panel?.styleMask, [.borderless, .nonactivatingPanel, .resizable])
        XCTAssertEqual(panel?.minSize, PanelPlacement.minimumWindowSize)
        XCTAssertEqual(panel?.level, .statusBar)
        XCTAssertTrue(panel?.collectionBehavior.contains(.canJoinAllSpaces) ?? false)
        XCTAssertTrue(panel?.collectionBehavior.contains(.fullScreenAuxiliary) ?? false)
        XCTAssertFalse(panel?.hidesOnDeactivate ?? true)
        XCTAssertFalse(panel?.isReleasedWhenClosed ?? true)
        XCTAssertEqual(panel?.canBecomeKey, true)
        XCTAssertFalse(panel?.canBecomeMain ?? true)
        XCTAssertEqual(panel?.hasShadow, true)
        // AppKit must never size this panel itself: a plain hosting view, no view controller.
        XCTAssertNil(panel?.contentViewController)
        XCTAssertNotNil(panel?.contentView)
    }

    /// Break-off always uses the popover's own place — never a saved position (which is only
    /// for launch) — even when a stale position was saved by an earlier drag.
    func testOpenAsWindowAlwaysUsesThePopoverFrameNeverASavedPosition() {
        let settings = AppSettings(suite: AppSettings.throwawaySuite())
        settings.windowTopLeft = CGPoint(x: 900, y: 800)
        let store = HuddleStore(settings: settings)
        let controller = FloatingPanelController(settings: settings, store: store)
        controller.showPanel = { _ in }
        controller.hidePanel = { _ in }
        controller.makeKeyAndFront = { _ in }
        controller.screens = { self.oneScreen }
        let popoverFrame = CGRect(x: 100, y: 100, width: 340, height: 400)
        controller.openAsWindow(popoverFrame: popoverFrame)
        XCTAssertEqual(controller.currentWindowPanel?.frame, PanelPlacement.clamp(popoverFrame, to: self.oneScreen))
    }

    /// Positions are saved the moment a panel is presented, not only after a drag.
    func testOpeningTheWindowSavesItsPositionImmediately() {
        let settings = AppSettings(suite: AppSettings.throwawaySuite())
        let store = HuddleStore(settings: settings)
        let controller = FloatingPanelController(settings: settings, store: store)
        controller.showPanel = { _ in }
        controller.hidePanel = { _ in }
        controller.makeKeyAndFront = { _ in }
        controller.screens = { self.oneScreen }
        let frame = CGRect(x: 123, y: 456, width: 340, height: 400)
        controller.openAsWindow(popoverFrame: frame)
        XCTAssertEqual(settings.windowTopLeft, PanelPlacement.topLeft(of: frame))
    }

    func testMinimizingSavesTheIconPositionImmediately() {
        let settings = AppSettings(suite: AppSettings.throwawaySuite())
        let store = HuddleStore(settings: settings)
        let controller = FloatingPanelController(settings: settings, store: store)
        controller.showPanel = { _ in }
        controller.hidePanel = { _ in }
        controller.makeKeyAndFront = { _ in }
        controller.screens = { self.oneScreen }
        controller.openAsWindow(popoverFrame: CGRect(x: 100, y: 100, width: 340, height: 400))
        controller.minimizeWindow()
        let iconFrame = controller.currentIconPanel?.frame
        XCTAssertNotNil(iconFrame)
        XCTAssertEqual(settings.iconTopLeft, iconFrame.map { PanelPlacement.topLeft(of: $0) })
    }

    func testIconPanelIsTransparentAndNeverKey() {
        let controller = makeController()
        controller.openAsWindow(popoverFrame: CGRect(x: 100, y: 100, width: 340, height: 400))
        controller.minimizeWindow()
        let icon = controller.currentIconPanel
        XCTAssertNotNil(icon)
        XCTAssertFalse(icon?.isOpaque ?? true)
        XCTAssertFalse(icon?.hasShadow ?? true)
        XCTAssertEqual(icon?.canBecomeKey, false)
        // The minimized icon stays fixed — never resizable, unlike the window.
        XCTAssertEqual(icon?.styleMask, [.borderless, .nonactivatingPanel])
        // A click between the robot's legs must not fall through to the app underneath, and
        // the tool tip must show even while the app isn't frontmost.
        XCTAssertEqual(icon?.ignoresMouseEvents, false)
        XCTAssertEqual(icon?.allowsToolTipsWhenApplicationIsInactive, true)
        // The real content size (padding, jump and badge included) — never a guess.
        XCTAssertEqual(icon?.frame.size, MascotIcon.contentSize)
    }

    func testFullModeCycle() {
        let controller = makeController()
        controller.openAsWindow(popoverFrame: CGRect(x: 100, y: 100, width: 340, height: 400))
        XCTAssertEqual(controller.mode, .window)
        controller.minimizeWindow()
        XCTAssertEqual(controller.mode, .icon)
        controller.expandFromIcon()
        XCTAssertEqual(controller.mode, .window)
        controller.close()
        XCTAssertEqual(controller.mode, .closed)
    }

    func testModePersistsAcrossControllerInstancesViaSettings() {
        let settings = AppSettings(suite: AppSettings.throwawaySuite())
        let store = HuddleStore(settings: settings)
        let controller = FloatingPanelController(settings: settings, store: store)
        controller.showPanel = { _ in }
        controller.hidePanel = { _ in }
        controller.makeKeyAndFront = { _ in }
        controller.screens = { self.oneScreen }
        controller.openAsWindow(popoverFrame: CGRect(x: 100, y: 100, width: 340, height: 400))
        XCTAssertEqual(settings.panelMode, .window)

        // A fresh instance always starts `.closed` (see `testControllerAlwaysStartsClosedRegardlessOfTheSavedMode`)
        // — it only reopens the saved mode once `restoreOnLaunch()` is actually called.
        let laterController = FloatingPanelController(settings: settings, store: store)
        XCTAssertEqual(laterController.mode, .closed)
        laterController.showPanel = { _ in }
        laterController.hidePanel = { _ in }
        laterController.makeKeyAndFront = { _ in }
        laterController.screens = { self.oneScreen }
        laterController.restoreOnLaunch()
        XCTAssertEqual(laterController.mode, .window)
    }

    func testMinimizeThenExpandWithoutMovingRestoresTheExactIconPosition() {
        let controller = makeController()
        controller.openAsWindow(popoverFrame: CGRect(x: 100, y: 500, width: 340, height: 400))
        controller.minimizeWindow()
        let firstIconFrame = controller.currentIconPanel?.frame
        controller.expandFromIcon()
        controller.minimizeWindow()
        XCTAssertEqual(controller.currentIconPanel?.frame, firstIconFrame)
    }

    /// A height change while the window is open (the content got taller/shorter) must never make
    /// the icon creep on the next minimize — only an actual move (a real drag) should.
    func testHeightChangeWhileOpenNeverMovesTheRestoredIconPosition() {
        let controller = makeController()
        controller.openAsWindow(popoverFrame: CGRect(x: 100, y: 20, width: 340, height: 400))
        controller.minimizeWindow()
        let firstIconFrame = controller.currentIconPanel?.frame
        controller.expandFromIcon()
        controller.contentHeightChanged(650)
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        controller.minimizeWindow()
        XCTAssertEqual(controller.currentIconPanel?.frame, firstIconFrame)
    }

    /// A real drag DOES forget the exact position, so the icon follows the window instead.
    func testDraggingTheWindowMakesTheIconFollowOnTheNextMinimize() {
        let controller = makeController()
        controller.openAsWindow(popoverFrame: CGRect(x: 100, y: 500, width: 340, height: 400))
        controller.minimizeWindow()
        let firstIconFrame = controller.currentIconPanel?.frame
        controller.expandFromIcon()
        controller.currentWindowPanel?.setFrameOrigin(CGPoint(x: 400, y: 500))
        controller.windowDidFinishDragging()
        controller.minimizeWindow()
        XCTAssertNotEqual(controller.currentIconPanel?.frame, firstIconFrame)
    }

    func testOnModeChangedFiresOnEveryTransition() {
        let controller = makeController()
        var seen: [PanelMode] = []
        controller.onModeChanged = { seen.append($0) }
        controller.openAsWindow(popoverFrame: CGRect(x: 100, y: 100, width: 340, height: 400))
        controller.minimizeWindow()
        controller.close()
        XCTAssertEqual(seen, [.window, .icon, .closed])
    }

    // MARK: - Height changes (the top edge stays put, applied on the next main-loop turn)

    func testHeightChangeIsAppliedOnTheNextMainLoopTurnNotSynchronously() {
        let controller = makeController()
        controller.openAsWindow(popoverFrame: CGRect(x: 100, y: 400, width: 340, height: 400))
        controller.contentHeightChanged(550)
        XCTAssertEqual(controller.currentWindowPanel?.frame.height, 400)
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertEqual(controller.currentWindowPanel?.frame.height, 550)
    }

    func testBreakOffKeepsThePopoverHeightUntilTheContentReportsItsOwn() {
        let controller = makeController()
        controller.openAsWindow(popoverFrame: CGRect(x: 100, y: 100, width: 340, height: 596))
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertEqual(controller.currentWindowPanel?.frame.height, 596)
    }

    func testNonFiniteOrNonPositiveHeightsAreIgnored() {
        let controller = makeController()
        controller.openAsWindow(popoverFrame: CGRect(x: 100, y: 400, width: 340, height: 400))
        controller.contentHeightChanged(CGFloat.nan)
        controller.contentHeightChanged(0)
        controller.contentHeightChanged(-10)
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertEqual(controller.currentWindowPanel?.frame.height, 400)
    }

    // MARK: - setPanelOpen kept true after the late `popoverDidClose`

    /// Mirrors the app delegate's own `popoverDidClose` guard: `PanelPlacement
    /// .popoverDidCloseShouldHaltPolling` must say "no" once the window/icon is the active
    /// surface, so a popover-close notification arriving right after a break-off never halts
    /// polling underneath the just-opened window.
    func testPopoverDidCloseNeverHaltsPollingOnceTheWindowIsOpen() {
        let controller = makeController()
        controller.openAsWindow(popoverFrame: CGRect(x: 100, y: 100, width: 340, height: 400))
        XCTAssertFalse(PanelPlacement.popoverDidCloseShouldHaltPolling(mode: controller.mode))
    }

    func testPopoverDidCloseHaltsPollingOnceActuallyClosed() {
        let controller = makeController()
        XCTAssertTrue(PanelPlacement.popoverDidCloseShouldHaltPolling(mode: controller.mode))
    }

    // MARK: - Esc / hot key decisions (thin wrapper over the pure functions, real controller state)

    func testHotKeyMinimizesOnlyWhenTheRealWindowIsKey() {
        let controller = makeController()
        controller.openAsWindow(popoverFrame: CGRect(x: 100, y: 100, width: 340, height: 400))
        // The test's `makeKeyAndFront` is a no-op, so the real panel is never actually key.
        XCTAssertFalse(controller.isWindowFocused)
        XCTAssertEqual(
            PanelPlacement.hotKeyAction(mode: controller.mode, windowIsFocused: controller.isWindowFocused), .focusWindow
        )
    }

    func testEscMinimizesWindowModeOnly() {
        let controller = makeController()
        XCTAssertFalse(PanelPlacement.escMinimizesWindow(mode: controller.mode))
        controller.openAsWindow(popoverFrame: CGRect(x: 100, y: 100, width: 340, height: 400))
        XCTAssertTrue(PanelPlacement.escMinimizesWindow(mode: controller.mode))
    }

    // MARK: - The window always shows the whole content (top and bottom never cut off)

    private func longAgent(steps: Int, lastLabel: String = "I have all the numbers.") -> HuddleAgent {
        let long = "Now the spec, with every difference as a numbered item, and a short list of iPhone screens to compare"
        let rows = (0..<steps).map { index in
            HuddleStep(
                id: "s\(index)", kind: .other,
                label: index == steps - 1 ? lastLabel : (index % 2 == 0 ? long : "Both sides now have pictures."),
                state: index == steps - 1 ? .running : .done
            )
        }
        return HuddleAgent(
            id: "pm", groupId: "g", role: .pm, title: "PM", statusLine: lastLabel, state: .working,
            progress: nil, steps: rows, terminal: nil, slackUrl: nil, requests: [], updatedAt: 1
        )
    }

    private func feed(_ agent: HuddleAgent) -> HuddleFeed {
        HuddleFeed(version: 1, generatedAt: 1, groups: [HuddleGroup(id: "g", title: "Project", slackUrl: nil, agents: [agent])])
    }

    private func settle(_ controller: FloatingPanelController) {
        for _ in 0..<12 {
            controller.currentWindowPanel?.contentView?.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
    }

    /// The height the same screen takes when nothing constrains it (a fresh view, popover path).
    private func wantedHeight(_ store: HuddleStore) -> CGFloat {
        let host = NSHostingController(rootView: HuddleRoot().environmentObject(store).environment(\.huddleFreezeAnimations, true))
        host.sizingOptions = [.preferredContentSize]
        host.view.frame = NSRect(x: 0, y: 0, width: 340, height: 1)
        for _ in 0..<6 {
            host.view.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        return host.view.fittingSize.height
    }

    func testWindowHeightFollowsALongDetailScreenAsItGrows() {
        let settings = AppSettings(suite: AppSettings.throwawaySuite())
        let store = HuddleStore(settings: settings)
        let controller = makeController(store: store)
        store.windowContentHeightChanged = { [weak controller] in controller?.contentHeightChanged($0) }
        store.linkState = .live
        store.feed = feed(longAgent(steps: 3))
        store.route = .list
        controller.openAsWindow(popoverFrame: CGRect(x: 100, y: 300, width: 340, height: 400))
        settle(controller)

        func check(_ what: String) {
            settle(controller)
            let got = controller.currentWindowPanel?.frame.height ?? 0
            let want = wantedHeight(store)
            XCTAssertEqual(got, want, accuracy: 1, "\(what): window \(got), content \(want)")
        }
        check("list")
        store.route = .agent(agentId: "pm")
        check("detail, 3 steps")
        store.feed = feed(longAgent(steps: 8))
        check("8 steps")
        store.feed = feed(longAgent(steps: 12))
        check("12 steps, 4 earlier")
        store.feed = feed(longAgent(steps: 12, lastLabel: "Everything I measured now lands within about 2 to 5 dp of iPhone, and the boxes match in size."))
        check("last step and status wrap to two lines")
        store.route = .list
        check("back to the list")
        store.route = .agent(agentId: "pm")
        check("detail again")
    }

    /// If the window is ever shorter than its content, the header must stay whole at the top.
    func testHeaderStaysAtTheTopWhenTheWindowIsShorterThanItsContent() throws {
        let settings = AppSettings(suite: AppSettings.throwawaySuite())
        let store = HuddleStore(settings: settings)
        let controller = makeController(store: store)
        store.linkState = .live
        store.feed = feed(longAgent(steps: 12))
        store.route = .agent(agentId: "pm")
        controller.openAsWindow(popoverFrame: CGRect(x: 100, y: 100, width: 340, height: 700))
        settle(controller)
        let panel = try XCTUnwrap(controller.currentWindowPanel)
        let tall = try headerRow(panel)
        panel.setFrame(CGRect(x: 100, y: 100, width: 340, height: 300), display: true)
        settle(controller)
        let short = try headerRow(panel)
        XCTAssertNotNil(tall)
        XCTAssertEqual(short, tall, "first drawn header row moved: tall \(String(describing: tall)), short \(String(describing: short))")
    }

    /// The first pixel row from the top with the back chevron's near-white pixels in it.
    private func headerRow(_ panel: NSPanel) throws -> Int? {
        let view = try XCTUnwrap(panel.contentView)
        let rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: rep)
        let scale = CGFloat(rep.pixelsWide) / view.bounds.width
        for y in 0..<Int(80 * scale) where y < rep.pixelsHigh {
            for x in Int(8 * scale)..<Int(34 * scale) {
                if let color = rep.colorAt(x: x, y: y), color.alphaComponent > 0.3,
                   let rgb = color.usingColorSpace(.deviceRGB), rgb.brightnessComponent > 0.45 { return y }
            }
        }
        return nil
    }

    // MARK: - Resizing (window-resize lane)

    /// Simulates a real edge/corner drag by calling the delegate methods directly (not by posting
    /// `NSWindow.willStartLiveResizeNotification`/`didEndLiveResizeNotification` through the
    /// default `NotificationCenter` — real Mac CI round 1 proved AppKit does not reliably forward
    /// a manually posted `didEndLiveResizeNotification` to the delegate the way it does for
    /// `willStartLiveResizeNotification`, even though both are documented the same way; calling
    /// the delegate methods themselves is exactly what AppKit's own mouse-tracking loop does).
    private func resizeLive(_ controller: FloatingPanelController, to frame: CGRect) {
        let panel = controller.currentWindowPanel
        controller.windowWillStartLiveResize(Notification(name: NSWindow.willStartLiveResizeNotification, object: panel))
        panel?.setFrame(frame, display: false)
        controller.windowDidEndLiveResize(Notification(name: NSWindow.didEndLiveResizeNotification, object: panel))
    }

    private func findScrollView(in view: NSView?) -> NSScrollView? {
        guard let view else { return nil }
        if let scrollView = view as? NSScrollView { return scrollView }
        for subview in view.subviews {
            if let found = findScrollView(in: subview) { return found }
        }
        return nil
    }

    func testLiveResizeStartSwitchesToUserSizedImmediately() {
        let settings = AppSettings(suite: AppSettings.throwawaySuite())
        let store = HuddleStore(settings: settings)
        let controller = makeController(store: store)
        controller.openAsWindow(popoverFrame: CGRect(x: 100, y: 100, width: 340, height: 400))
        XCTAssertFalse(store.windowUserSized)
        controller.windowWillStartLiveResize(Notification(name: NSWindow.willStartLiveResizeNotification, object: controller.currentWindowPanel))
        XCTAssertTrue(store.windowUserSized)
    }

    func testLiveResizeEndSavesTheSizeAndThePosition() {
        let settings = AppSettings(suite: AppSettings.throwawaySuite())
        let store = HuddleStore(settings: settings)
        let controller = FloatingPanelController(settings: settings, store: store)
        controller.showPanel = { _ in }
        controller.hidePanel = { _ in }
        controller.makeKeyAndFront = { _ in }
        controller.screens = { self.oneScreen }
        controller.openAsWindow(popoverFrame: CGRect(x: 100, y: 100, width: 340, height: 400))
        let resized = CGRect(x: 80, y: 90, width: 420, height: 500) // moved from the top/left too
        resizeLive(controller, to: resized)
        XCTAssertEqual(settings.windowSize, CGSize(width: 420, height: 500))
        XCTAssertEqual(settings.windowTopLeft, PanelPlacement.topLeft(of: resized))
    }

    func testUserSizedWindowIgnoresContentHeightChanges() {
        let settings = AppSettings(suite: AppSettings.throwawaySuite())
        let store = HuddleStore(settings: settings)
        let controller = makeController(store: store)
        controller.openAsWindow(popoverFrame: CGRect(x: 100, y: 100, width: 340, height: 400))
        resizeLive(controller, to: CGRect(x: 100, y: 100, width: 500, height: 600))
        controller.contentHeightChanged(900)
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertEqual(controller.currentWindowPanel?.frame.height, 600)
    }

    /// Content growing or shrinking must leave a user-sized window's frame alone — checked
    /// through the real pipeline (`store.windowContentHeightChanged` wired to the controller,
    /// real route/feed changes triggering `HuddleRoot`'s own geometry report), not just a direct
    /// `contentHeightChanged` call.
    func testUserSizedWindowFrameIsUnaffectedByContentGrowingOrShrinking() {
        let settings = AppSettings(suite: AppSettings.throwawaySuite())
        let store = HuddleStore(settings: settings)
        let controller = makeController(store: store)
        store.windowContentHeightChanged = { [weak controller] in controller?.contentHeightChanged($0) }
        store.linkState = .live
        store.feed = feed(longAgent(steps: 1))
        store.route = .list
        controller.openAsWindow(popoverFrame: CGRect(x: 100, y: 300, width: 340, height: 400))
        resizeLive(controller, to: CGRect(x: 100, y: 300, width: 400, height: 350))
        settle(controller)
        let sizeAfterResize = controller.currentWindowPanel?.frame.size
        store.route = .agent(agentId: "pm")
        store.feed = feed(longAgent(steps: 12))
        settle(controller)
        XCTAssertEqual(controller.currentWindowPanel?.frame.size, sizeAfterResize)
        store.route = .list
        settle(controller)
        XCTAssertEqual(controller.currentWindowPanel?.frame.size, sizeAfterResize)
    }

    func testHeaderStaysAtTheSameTopOffsetAtMinimumAndLargeSize() throws {
        let settings = AppSettings(suite: AppSettings.throwawaySuite())
        let store = HuddleStore(settings: settings)
        let controller = makeController(store: store)
        store.linkState = .live
        store.feed = feed(longAgent(steps: 12))
        store.route = .agent(agentId: "pm")
        controller.openAsWindow(popoverFrame: CGRect(x: 100, y: 100, width: 340, height: 700))
        resizeLive(controller, to: CGRect(x: 100, y: 100, width: 300, height: 180))
        settle(controller)
        let panel = try XCTUnwrap(controller.currentWindowPanel)
        let small = try headerRow(panel)
        panel.setFrame(CGRect(x: 100, y: 100, width: 600, height: 700), display: true)
        settle(controller)
        let large = try headerRow(panel)
        XCTAssertNotNil(small)
        XCTAssertEqual(small, large, "header row moved between sizes: small \(String(describing: small)), large \(String(describing: large))")
    }

    /// A long detail screen at the MINIMUM size must never grow the window to fit — the body
    /// scrolls, and scrolling all the way down must actually reach the last row.
    func testLongDetailAtMinimumSizeIsScrollableAndReachesItsLastRow() throws {
        let settings = AppSettings(suite: AppSettings.throwawaySuite())
        let store = HuddleStore(settings: settings)
        let controller = makeController(store: store)
        store.linkState = .live
        store.feed = feed(longAgent(steps: 20, lastLabel: "LAST ROW MARKER"))
        store.route = .agent(agentId: "pm")
        controller.openAsWindow(popoverFrame: CGRect(x: 100, y: 100, width: 340, height: 700))
        resizeLive(controller, to: CGRect(x: 100, y: 100, width: 300, height: 180))
        settle(controller)
        let panel = try XCTUnwrap(controller.currentWindowPanel)
        XCTAssertEqual(panel.frame.size, CGSize(width: 300, height: 180), "the window must never grow to fit tall content")
        let scrollView = try XCTUnwrap(findScrollView(in: panel.contentView))
        let doc = try XCTUnwrap(scrollView.documentView)
        XCTAssertGreaterThan(doc.frame.height, scrollView.contentView.bounds.height, "content must actually be taller than the viewport")
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: doc.frame.height - scrollView.contentView.bounds.height))
        scrollView.reflectScrolledClipView(scrollView.contentView)
        settle(controller)
        XCTAssertEqual(scrollView.contentView.bounds.maxY, doc.frame.height, accuracy: 1, "scrolling to the bottom must actually reach the last row")
    }

    /// Short content in a LARGE user-sized window must still let the body fill the remaining
    /// height, not shrink back down to its own natural size.
    func testBodyFillsALargeUserSizedWindow() throws {
        let settings = AppSettings(suite: AppSettings.throwawaySuite())
        let store = HuddleStore(settings: settings)
        let controller = makeController(store: store)
        store.linkState = .live
        store.feed = feed(longAgent(steps: 1))
        store.route = .agent(agentId: "pm")
        controller.openAsWindow(popoverFrame: CGRect(x: 100, y: 100, width: 340, height: 400))
        resizeLive(controller, to: CGRect(x: 100, y: 100, width: 560, height: 700))
        settle(controller)
        let panel = try XCTUnwrap(controller.currentWindowPanel)
        let scrollView = try XCTUnwrap(findScrollView(in: panel.contentView))
        XCTAssertGreaterThan(scrollView.frame.height, 500, "short content must not shrink the scroll area in a large window")
    }

    func testSavedSizeSurvivesMinimizeExpandCloseReopenAndANewController() {
        let settings = AppSettings(suite: AppSettings.throwawaySuite())
        let store = HuddleStore(settings: settings)
        let controller = FloatingPanelController(settings: settings, store: store)
        controller.showPanel = { _ in }
        controller.hidePanel = { _ in }
        controller.makeKeyAndFront = { _ in }
        controller.screens = { self.oneScreen }
        controller.openAsWindow(popoverFrame: CGRect(x: 100, y: 100, width: 340, height: 400))
        resizeLive(controller, to: CGRect(x: 100, y: 100, width: 420, height: 480))

        controller.minimizeWindow()
        controller.expandFromIcon()
        XCTAssertEqual(controller.currentWindowPanel?.frame.size, CGSize(width: 420, height: 480))

        controller.close()
        controller.openAsWindow(popoverFrame: CGRect(x: 50, y: 50, width: 340, height: 400))
        XCTAssertEqual(controller.currentWindowPanel?.frame.size, CGSize(width: 420, height: 480))

        let laterController = FloatingPanelController(settings: settings, store: HuddleStore(settings: settings))
        laterController.showPanel = { _ in }
        laterController.hidePanel = { _ in }
        laterController.makeKeyAndFront = { _ in }
        laterController.screens = { self.oneScreen }
        laterController.restoreOnLaunch()
        XCTAssertEqual(laterController.currentWindowPanel?.frame.size, CGSize(width: 420, height: 480))
    }

    func testSmallScreenClampsWithoutOverwritingTheSavedSize() {
        let settings = AppSettings(suite: AppSettings.throwawaySuite())
        let store = HuddleStore(settings: settings)
        let controller = FloatingPanelController(settings: settings, store: store)
        controller.showPanel = { _ in }
        controller.hidePanel = { _ in }
        controller.makeKeyAndFront = { _ in }
        controller.screens = { self.oneScreen }
        controller.openAsWindow(popoverFrame: CGRect(x: 100, y: 100, width: 340, height: 400))
        resizeLive(controller, to: CGRect(x: 100, y: 100, width: 600, height: 700))
        XCTAssertEqual(settings.windowSize, CGSize(width: 600, height: 700))

        let smallScreen = [CGRect(x: 0, y: 0, width: 500, height: 500)]
        let smallScreenController = FloatingPanelController(settings: settings, store: HuddleStore(settings: settings))
        smallScreenController.showPanel = { _ in }
        smallScreenController.hidePanel = { _ in }
        smallScreenController.makeKeyAndFront = { _ in }
        smallScreenController.screens = { smallScreen }
        smallScreenController.restoreOnLaunch()

        XCTAssertEqual(smallScreenController.currentWindowPanel?.frame.width, 500)
        XCTAssertEqual(smallScreenController.currentWindowPanel?.frame.height, 500)
        // The saved size itself is untouched — a later launch on a bigger screen sees it again.
        XCTAssertEqual(settings.windowSize, CGSize(width: 600, height: 700))
    }

    /// A press on an edge without dragging must not freeze the window at its current size.
    func testPressingAnEdgeWithoutDraggingKeepsFittingTheContent() {
        let settings = AppSettings(suite: AppSettings.throwawaySuite())
        let store = HuddleStore(settings: settings)
        let controller = FloatingPanelController(settings: settings, store: store)
        controller.showPanel = { _ in }
        controller.hidePanel = { _ in }
        controller.makeKeyAndFront = { _ in }
        controller.screens = { self.oneScreen }
        let frame = CGRect(x: 100, y: 300, width: 340, height: 400)
        controller.openAsWindow(popoverFrame: frame)
        resizeLive(controller, to: frame)
        XCTAssertFalse(store.windowUserSized)
        XCTAssertNil(settings.windowSize)
        controller.contentHeightChanged(450)
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertEqual(controller.currentWindowPanel?.frame.height, 450)
    }

    /// Unplugging a monitor shrinks the window to fit; plugging it back in restores his size.
    func testHisSizeComesBackWhenABiggerScreenReturns() {
        let controller = makeController()
        var available = oneScreen
        controller.screens = { available }
        controller.openAsWindow(popoverFrame: CGRect(x: 0, y: 100, width: 340, height: 400))
        let settingsSize = CGSize(width: 600, height: 700)
        resizeLive(controller, to: CGRect(origin: CGPoint(x: 0, y: 100), size: settingsSize))
        available = [CGRect(x: 0, y: 0, width: 500, height: 500)]
        controller.reclampToCurrentScreens()
        XCTAssertEqual(controller.currentWindowPanel?.frame.size, CGSize(width: 500, height: 500))
        available = oneScreen
        controller.reclampToCurrentScreens()
        XCTAssertEqual(controller.currentWindowPanel?.frame.size, settingsSize)
    }

    func testMaximumSizeFollowsTheScreenTheWindowIsDraggedTo() {
        let controller = makeController()
        let big = CGRect(x: 1440, y: 0, width: 2560, height: 1415)
        controller.screens = { [CGRect(x: 0, y: 0, width: 1440, height: 900), big] }
        controller.openAsWindow(popoverFrame: CGRect(x: 100, y: 100, width: 340, height: 400))
        XCTAssertEqual(controller.currentWindowPanel?.maxSize, CGSize(width: 1440, height: 900))
        controller.currentWindowPanel?.setFrameOrigin(CGPoint(x: 2000, y: 300))
        controller.windowDidFinishDragging()
        XCTAssertEqual(controller.currentWindowPanel?.maxSize, big.size)
    }

    func testDraggingABigWindowToASmallerScreenFitsItThereAndKeepsHisSize() {
        let settings = AppSettings(suite: AppSettings.throwawaySuite())
        let controller = FloatingPanelController(settings: settings, store: HuddleStore(settings: settings))
        controller.showPanel = { _ in }
        controller.hidePanel = { _ in }
        controller.makeKeyAndFront = { _ in }
        let small = CGRect(x: 2560, y: 0, width: 1280, height: 775)
        controller.screens = { [CGRect(x: 0, y: 0, width: 2560, height: 1415), small] }
        controller.openAsWindow(popoverFrame: CGRect(x: 100, y: 100, width: 340, height: 400))
        resizeLive(controller, to: CGRect(x: 100, y: 100, width: 700, height: 1200))
        controller.currentWindowPanel?.setFrameOrigin(CGPoint(x: 2800, y: -200))
        controller.windowDidFinishDragging()
        let frame = controller.currentWindowPanel?.frame ?? .zero
        XCTAssertEqual(frame.size, CGSize(width: 700, height: 775))
        XCTAssertTrue(small.contains(frame))
        XCTAssertEqual(settings.windowSize, CGSize(width: 700, height: 1200))
    }

    /// A window that fits its screen may hang over an edge, as before.
    func testDraggingAWindowPartlyOffScreenLeavesItThere() {
        let controller = makeController()
        controller.openAsWindow(popoverFrame: CGRect(x: 100, y: 100, width: 340, height: 400))
        controller.currentWindowPanel?.setFrameOrigin(CGPoint(x: -120, y: 100))
        controller.windowDidFinishDragging()
        XCTAssertEqual(controller.currentWindowPanel?.frame, CGRect(x: -120, y: 100, width: 340, height: 400))
    }
}
#endif
