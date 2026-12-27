#if canImport(HuddleCore)
// Linux: `FloatingPanelController` is AppKit, never compiled into the `HuddleCore` package —
// this suite only runs via Xcode on macOS, same split as `SnapshotRunnerTests`.
#else
import AppKit
import XCTest
@testable import Agent_Huddle

/// Every controller here is given no-op `showPanel`/`hidePanel`/`makeKeyAndFront` closures
/// (the brief's "an injected 'show' so tests NEVER put a window on screen, take focus or touch
/// `UserDefaults.standard`") and a fixed fake `screens()` — real `NSPanel` objects are still
/// created (so panel-property assertions are meaningful), just never ordered on screen.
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

    func testOpenAsWindowSetsModeWindowAndBuildsARealPanel() {
        let controller = makeController()
        controller.openAsWindow(popoverFrame: CGRect(x: 100, y: 100, width: 340, height: 400))
        XCTAssertEqual(controller.mode, .window)
        let panel = controller.currentWindowPanel
        XCTAssertNotNil(panel)
        XCTAssertEqual(panel?.styleMask, [.borderless, .nonactivatingPanel])
        XCTAssertEqual(panel?.level, .statusBar)
        XCTAssertTrue(panel?.collectionBehavior.contains(.canJoinAllSpaces) ?? false)
        XCTAssertTrue(panel?.collectionBehavior.contains(.fullScreenAuxiliary) ?? false)
        XCTAssertFalse(panel?.hidesOnDeactivate ?? true)
        XCTAssertFalse(panel?.isReleasedWhenClosed ?? true)
        XCTAssertEqual(panel?.canBecomeKey, true)
        XCTAssertFalse(panel?.canBecomeMain ?? true)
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
    }

    /// Mode transitions: closed, window, icon, window, closed.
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

        let laterController = FloatingPanelController(settings: settings, store: store)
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

    func testOnModeChangedFiresOnEveryTransition() {
        let controller = makeController()
        var seen: [PanelMode] = []
        controller.onModeChanged = { seen.append($0) }
        controller.openAsWindow(popoverFrame: CGRect(x: 100, y: 100, width: 340, height: 400))
        controller.minimizeWindow()
        controller.close()
        XCTAssertEqual(seen, [.window, .icon, .closed])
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
}
#endif
