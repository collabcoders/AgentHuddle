#if canImport(HuddleCore)
import HuddleCore
#else
@testable import Agent_Huddle
#endif
import XCTest

final class PanelPlacementTests: XCTestCase {
    // A primary screen at the origin, and a secondary screen to its right.
    private let mainScreen = CGRect(x: 0, y: 0, width: 1440, height: 900)
    private let rightScreen = CGRect(x: 1440, y: 0, width: 1920, height: 1080)
    // A screen to the LEFT of the main one, negative x.
    private let leftScreen = CGRect(x: -1920, y: 0, width: 1920, height: 1080)

    // MARK: - screen(for:among:)

    func testScreenPicksTheLargestOverlap() {
        let frame = CGRect(x: 1300, y: 10, width: 100, height: 100) // entirely over mainScreen
        XCTAssertEqual(PanelPlacement.screen(for: frame, among: [mainScreen, rightScreen]), mainScreen)
    }

    func testScreenFallsBackToNearestWhenThereIsNoOverlap() {
        // Entirely off every screen, but closest (by center) to rightScreen.
        let frame = CGRect(x: 3000, y: 2000, width: 10, height: 10)
        XCTAssertEqual(PanelPlacement.screen(for: frame, among: [mainScreen, rightScreen]), rightScreen)
    }

    func testEmptyScreenListReturnsNil() {
        XCTAssertNil(PanelPlacement.screen(for: mainScreen, among: []))
    }

    // MARK: - clamp

    func testClampMovesAnOffscreenFrameFullyOntoItsScreen() {
        let frame = CGRect(x: -50, y: -50, width: 300, height: 400)
        let clamped = PanelPlacement.clamp(frame, to: [mainScreen])
        XCTAssertEqual(clamped.minX, 0)
        XCTAssertEqual(clamped.minY, 0)
        XCTAssertEqual(clamped.width, 300)
        XCTAssertEqual(clamped.height, 400)
    }

    func testClampLeavesAnAlreadyOnscreenFrameUntouched() {
        let frame = CGRect(x: 100, y: 100, width: 340, height: 400)
        XCTAssertEqual(PanelPlacement.clamp(frame, to: [mainScreen]), frame)
    }

    func testClampWithEmptyScreenListReturnsInputUnchanged() {
        let frame = CGRect(x: -999, y: -999, width: 10, height: 10)
        XCTAssertEqual(PanelPlacement.clamp(frame, to: []), frame)
    }

    func testClampPicksTheRightScreenAmongTwo() {
        let frame = CGRect(x: 1500, y: 50, width: 340, height: 400)
        let clamped = PanelPlacement.clamp(frame, to: [mainScreen, rightScreen])
        XCTAssertTrue(rightScreen.contains(CGPoint(x: clamped.midX, y: clamped.midY)))
    }

    func testClampOntoAScreenLeftOfTheMainOneWithNegativeX() {
        let frame = CGRect(x: -2100, y: 50, width: 340, height: 400)
        let clamped = PanelPlacement.clamp(frame, to: [mainScreen, leftScreen])
        XCTAssertEqual(clamped.minX, leftScreen.minX)
    }

    func testClampRejectsNonFiniteFrames() {
        let frame = CGRect(x: CGFloat.nan, y: 0, width: 10, height: 10)
        XCTAssertEqual(PanelPlacement.clamp(frame, to: [mainScreen]).origin.x.isNaN, true)
    }

    func testClampWhenTheDisplayIsGoneFallsBackToTheRemainingScreen() {
        // The frame's own saved screen no longer exists; only `mainScreen` is left.
        let frame = CGRect(x: 1500, y: 50, width: 340, height: 400)
        let clamped = PanelPlacement.clamp(frame, to: [mainScreen])
        XCTAssertTrue(mainScreen.contains(CGPoint(x: clamped.midX, y: clamped.midY)))
    }

    // MARK: - minimize / expand round trip

    func testMinimizeTakesTheWindowsTopRightCorner() {
        let window = CGRect(x: 100, y: 100, width: 340, height: 400)
        let icon = PanelPlacement.minimize(windowFrame: window, iconSize: CGSize(width: 44, height: 44), exactIconFrameIfUnmoved: nil, screens: [mainScreen])
        XCTAssertEqual(icon.maxX, window.maxX)
        XCTAssertEqual(icon.maxY, window.maxY)
    }

    func testNilExactIconFrameComputesFreshFromTheWindowsCurrentFrame() {
        let movedWindow = CGRect(x: 580, y: 440, width: 340, height: 400)
        let icon = PanelPlacement.minimize(windowFrame: movedWindow, iconSize: CGSize(width: 44, height: 44), exactIconFrameIfUnmoved: nil, screens: [mainScreen])
        XCTAssertEqual(icon.maxX, movedWindow.maxX)
        XCTAssertEqual(icon.maxY, movedWindow.maxY)
    }

    func testExactIconFrameIfUnmovedWinsRegardlessOfTheWindowsCurrentHeight() {
        // A height change since expand (the window's frame below has a different height than
        // whatever it was when it expanded) must never affect the result once the caller says
        // nothing actually moved.
        let rememberedIcon = CGRect(x: 1380, y: 840, width: 44, height: 44)
        let windowWithDifferentHeight = CGRect(x: 1084, y: 400, width: 340, height: 484)
        let icon = PanelPlacement.minimize(
            windowFrame: windowWithDifferentHeight, iconSize: CGSize(width: 44, height: 44),
            exactIconFrameIfUnmoved: rememberedIcon, screens: [mainScreen]
        )
        XCTAssertEqual(icon, PanelPlacement.clamp(rememberedIcon, to: [mainScreen]))
    }

    func testExpandTakesTheIconsTopRightCorner() {
        // Enough room on every side that the clamp is a no-op, isolating the corner-mapping math.
        let icon = CGRect(x: 700, y: 700, width: 44, height: 44)
        let window = PanelPlacement.expand(iconFrame: icon, windowSize: CGSize(width: 340, height: 400), screens: [mainScreen])
        XCTAssertEqual(window.maxX, icon.maxX)
        XCTAssertEqual(window.maxY, icon.maxY)
    }

    func testExpandClampsToTheScreenTheIconIsOnNotTheWindowsOwnBestOverlap() {
        // The icon sits at the very edge of rightScreen; the resulting window would overlap
        // mainScreen more if picked by the window's own frame, but must stay on rightScreen.
        let icon = CGRect(x: rightScreen.minX + 10, y: 50, width: 44, height: 44)
        let window = PanelPlacement.expand(iconFrame: icon, windowSize: CGSize(width: 340, height: 400), screens: [mainScreen, rightScreen])
        XCTAssertTrue(rightScreen.contains(CGPoint(x: window.midX, y: window.midY)))
    }

    func testOpenMinimizeOpenMinimizeEndsAtTheSameIconPositionWhenTheWindowNeverMoved() {
        let originalIcon = CGRect(x: mainScreen.maxX - 60, y: mainScreen.maxY - 60, width: 44, height: 44)
        let windowAfterExpand = PanelPlacement.expand(iconFrame: originalIcon, windowSize: CGSize(width: 340, height: 400), screens: [mainScreen])
        // Minimize right back without the window ever moving: must restore the EXACT icon frame,
        // not whatever the top-right-corner math would compute fresh (which could creep inward
        // near a screen edge, since the window itself got clamped on expand).
        let icon1 = PanelPlacement.minimize(
            windowFrame: windowAfterExpand, iconSize: CGSize(width: 44, height: 44),
            exactIconFrameIfUnmoved: originalIcon, screens: [mainScreen]
        )
        XCTAssertEqual(icon1, PanelPlacement.clamp(originalIcon, to: [mainScreen]))

        // Open again from icon1, minimize again without moving: still the same icon position.
        let windowAfterExpand2 = PanelPlacement.expand(iconFrame: icon1, windowSize: CGSize(width: 340, height: 400), screens: [mainScreen])
        let icon2 = PanelPlacement.minimize(
            windowFrame: windowAfterExpand2, iconSize: CGSize(width: 44, height: 44),
            exactIconFrameIfUnmoved: icon1, screens: [mainScreen]
        )
        XCTAssertEqual(icon2, icon1)
    }

    func testWindowMovedInBetweenMakesTheIconFollowTheWindowInstead() {
        let originalIcon = CGRect(x: 500, y: 500, width: 44, height: 44)
        let windowAfterExpand = PanelPlacement.expand(iconFrame: originalIcon, windowSize: CGSize(width: 340, height: 400), screens: [mainScreen])
        // Simulate a drag: the window moved after it was opened, so the caller (the controller)
        // no longer passes a remembered icon frame.
        let movedWindow = windowAfterExpand.offsetBy(dx: 80, dy: -30)
        let icon = PanelPlacement.minimize(
            windowFrame: movedWindow, iconSize: CGSize(width: 44, height: 44),
            exactIconFrameIfUnmoved: nil, screens: [mainScreen]
        )
        XCTAssertEqual(icon.maxX, movedWindow.maxX)
        XCTAssertEqual(icon.maxY, movedWindow.maxY)
        XCTAssertNotEqual(icon, PanelPlacement.clamp(originalIcon, to: [mainScreen]))
    }

    func testIconAtEveryScreenEdgeStaysClamped() {
        let edges: [CGPoint] = [
            CGPoint(x: mainScreen.minX - 20, y: mainScreen.minY - 20),
            CGPoint(x: mainScreen.maxX - 10, y: mainScreen.maxY - 10),
        ]
        for corner in edges {
            let icon = CGRect(x: corner.x, y: corner.y, width: 44, height: 44)
            let clamped = PanelPlacement.clamp(icon, to: [mainScreen])
            XCTAssertTrue(mainScreen.contains(CGPoint(x: clamped.midX, y: clamped.midY)))
        }
    }

    // MARK: - height change

    func testHeightChangeKeepsTheTopLeftCorner() {
        let frame = CGRect(x: 100, y: 500, width: 340, height: 200)
        let topLeftBefore = PanelPlacement.topLeft(of: frame)
        let resized = PanelPlacement.heightChanged(currentFrame: frame, newHeight: 350, screens: [mainScreen])
        XCTAssertEqual(PanelPlacement.topLeft(of: resized), topLeftBefore)
    }

    func testHeightChangeMovesUpWhenTheBottomWouldLeaveTheScreen() {
        let frame = CGRect(x: 100, y: 50, width: 340, height: 200) // top at y=250
        let resized = PanelPlacement.heightChanged(currentFrame: frame, newHeight: 500, screens: [mainScreen])
        // A naive "keep top-left" would put the bottom at 250 - 500 = -250, off mainScreen.
        XCTAssertEqual(resized.minY, mainScreen.minY)
        XCTAssertEqual(resized.height, 500)
    }

    // MARK: - top-left <-> frame

    func testTopLeftFrameRoundTrip() {
        let topLeft = CGPoint(x: 42, y: 777)
        let size = CGSize(width: 340, height: 250)
        let frame = PanelPlacement.frame(topLeft: topLeft, size: size)
        XCTAssertEqual(PanelPlacement.topLeft(of: frame), topLeft)
        XCTAssertEqual(frame.size, size)
    }

    // MARK: - drag threshold

    func testClickVsDragThreshold() {
        XCTAssertFalse(PanelPlacement.isDrag(from: CGPoint(x: 0, y: 0), to: CGPoint(x: 2, y: 2)))
        XCTAssertTrue(PanelPlacement.isDrag(from: CGPoint(x: 0, y: 0), to: CGPoint(x: 4, y: 0)))
        XCTAssertTrue(PanelPlacement.isDrag(from: CGPoint(x: 0, y: 0), to: CGPoint(x: 0, y: -4)))
    }

    // MARK: - validating saved values

    func testValidatedRejectsNonFiniteOrMissingPoints() {
        XCTAssertNil(PanelPlacement.validated(nil))
        XCTAssertNil(PanelPlacement.validated(CGPoint(x: CGFloat.nan, y: 0)))
        XCTAssertNil(PanelPlacement.validated(CGPoint(x: 0, y: CGFloat.infinity)))
        XCTAssertEqual(PanelPlacement.validated(CGPoint(x: 10, y: 20)), CGPoint(x: 10, y: 20))
    }

    // MARK: - PanelMode

    func testPanelModeFromStoredUnknownOrMissingIsClosed() {
        XCTAssertEqual(PanelMode.from(stored: nil), .closed)
        XCTAssertEqual(PanelMode.from(stored: "garbage"), .closed)
        XCTAssertEqual(PanelMode.from(stored: "window"), .window)
        XCTAssertEqual(PanelMode.from(stored: "icon"), .icon)
        XCTAssertEqual(PanelMode.from(stored: "closed"), .closed)
    }

    // MARK: - Decisions

    func testBringToFrontAction() {
        XCTAssertEqual(PanelPlacement.bringToFrontAction(mode: .closed), .openPopover)
        XCTAssertEqual(PanelPlacement.bringToFrontAction(mode: .icon), .expandFromIcon)
        XCTAssertEqual(PanelPlacement.bringToFrontAction(mode: .window), .focusWindow)
    }

    func testHotKeyActionMinimizesOnlyWhenTheWindowAlreadyHasFocus() {
        XCTAssertEqual(PanelPlacement.hotKeyAction(mode: .window, windowIsFocused: true), .minimizeWindow)
        XCTAssertEqual(PanelPlacement.hotKeyAction(mode: .window, windowIsFocused: false), .focusWindow)
        XCTAssertEqual(PanelPlacement.hotKeyAction(mode: .icon, windowIsFocused: true), .expandFromIcon)
        XCTAssertEqual(PanelPlacement.hotKeyAction(mode: .closed, windowIsFocused: true), .openPopover)
    }

    func testEscMinimizesOnlyInWindowMode() {
        XCTAssertTrue(PanelPlacement.escMinimizesWindow(mode: .window))
        XCTAssertFalse(PanelPlacement.escMinimizesWindow(mode: .icon))
        XCTAssertFalse(PanelPlacement.escMinimizesWindow(mode: .closed))
    }

    func testLaunchActionBackgroundAlwaysShowsNothing() {
        for mode in [PanelMode.closed, .window, .icon] {
            XCTAssertEqual(PanelPlacement.launchAction(mode: mode, opensPanel: false), .showNothing)
        }
    }

    func testLaunchActionReopensExactlyHowItWasLeft() {
        XCTAssertEqual(PanelPlacement.launchAction(mode: .closed, opensPanel: true), .openPopover)
        XCTAssertEqual(PanelPlacement.launchAction(mode: .window, opensPanel: true), .showWindow)
        XCTAssertEqual(PanelPlacement.launchAction(mode: .icon, opensPanel: true), .showIcon)
    }

    func testPopoverDidCloseOnlyHaltsPollingWhenActuallyClosed() {
        XCTAssertTrue(PanelPlacement.popoverDidCloseShouldHaltPolling(mode: .closed))
        XCTAssertFalse(PanelPlacement.popoverDidCloseShouldHaltPolling(mode: .window))
        XCTAssertFalse(PanelPlacement.popoverDidCloseShouldHaltPolling(mode: .icon))
    }

    // MARK: - Resizing

    func testMinimumWindowSizeIs300By180() {
        XCTAssertEqual(PanelPlacement.minimumWindowSize, CGSize(width: 300, height: 180))
    }

    func testValidatedSizeRejectsNilNonFiniteOrBelowMinimum() {
        XCTAssertNil(PanelPlacement.validated(nil as CGSize?))
        XCTAssertNil(PanelPlacement.validated(CGSize(width: CGFloat.nan, height: 300)))
        XCTAssertNil(PanelPlacement.validated(CGSize(width: 300, height: CGFloat.infinity)))
        XCTAssertNil(PanelPlacement.validated(CGSize(width: 299, height: 400))) // width just under minimum
        XCTAssertNil(PanelPlacement.validated(CGSize(width: 400, height: 179))) // height just under minimum
    }

    func testValidatedSizeAcceptsAtOrAboveTheMinimum() {
        XCTAssertEqual(PanelPlacement.validated(CGSize(width: 300, height: 180)), CGSize(width: 300, height: 180))
        XCTAssertEqual(PanelPlacement.validated(CGSize(width: 560, height: 700)), CGSize(width: 560, height: 700))
    }

    func testValidatedSizeRespectsACustomMinimum() {
        XCTAssertNil(PanelPlacement.validated(CGSize(width: 44, height: 44), minimum: CGSize(width: 50, height: 50)))
        XCTAssertEqual(
            PanelPlacement.validated(CGSize(width: 50, height: 50), minimum: CGSize(width: 50, height: 50)),
            CGSize(width: 50, height: 50)
        )
    }

    func testOpenWindowSizeUsesTheValidatedSavedSizeWhenThereIsOne() {
        let fit = CGSize(width: 340, height: 400)
        XCTAssertEqual(PanelPlacement.openWindowSize(saved: CGSize(width: 560, height: 700), fitToContent: fit), CGSize(width: 560, height: 700))
    }

    func testOpenWindowSizeFallsBackToFitToContentWhenNothingIsSavedOrItIsInvalid() {
        let fit = CGSize(width: 340, height: 400)
        XCTAssertEqual(PanelPlacement.openWindowSize(saved: nil, fitToContent: fit), fit)
        XCTAssertEqual(PanelPlacement.openWindowSize(saved: CGSize(width: 100, height: 100), fitToContent: fit), fit)
        XCTAssertEqual(PanelPlacement.openWindowSize(saved: CGSize(width: CGFloat.nan, height: 400), fitToContent: fit), fit)
    }
}
