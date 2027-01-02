#if canImport(HuddleCore)
// Linux: `AppSettings` is an App-layer file (UserDefaults-backed), never compiled into the
// `HuddleCore` package — this suite only runs via Xcode on macOS, same split as
// `SnapshotRunnerTests`.
#else
import XCTest
@testable import Agent_Huddle

/// Round trip on a throwaway suite only (never `.standard` — Johnny's real defaults).
final class AppSettingsTests: XCTestCase {
    private func settings() -> AppSettings {
        AppSettings(suite: AppSettings.throwawaySuite())
    }

    func testPanelModeDefaultsToClosed() {
        XCTAssertEqual(settings().panelMode, .closed)
    }

    func testPanelModeRoundTrips() {
        let s = settings()
        s.panelMode = .window
        XCTAssertEqual(s.panelMode, .window)
        s.panelMode = .icon
        XCTAssertEqual(s.panelMode, .icon)
        s.panelMode = .closed
        XCTAssertEqual(s.panelMode, .closed)
    }

    func testWindowAndIconTopLeftDefaultToNil() {
        let s = settings()
        XCTAssertNil(s.windowTopLeft)
        XCTAssertNil(s.iconTopLeft)
    }

    func testWindowAndIconTopLeftRoundTripIndependently() {
        let s = settings()
        s.windowTopLeft = CGPoint(x: 42, y: 777)
        s.iconTopLeft = CGPoint(x: -10, y: 5)
        XCTAssertEqual(s.windowTopLeft, CGPoint(x: 42, y: 777))
        XCTAssertEqual(s.iconTopLeft, CGPoint(x: -10, y: 5))
    }

    func testSettingANonFinitePointClearsItInstead() {
        let s = settings()
        s.windowTopLeft = CGPoint(x: 1, y: 1)
        s.windowTopLeft = CGPoint(x: CGFloat.nan, y: 0)
        XCTAssertNil(s.windowTopLeft)
    }

    func testSettingNilClearsAPreviouslySavedPoint() {
        let s = settings()
        s.iconTopLeft = CGPoint(x: 5, y: 5)
        s.iconTopLeft = nil
        XCTAssertNil(s.iconTopLeft)
    }

    // MARK: - windowSize (window-resize lane)

    func testWindowSizeDefaultsToNil() {
        XCTAssertNil(settings().windowSize)
    }

    func testWindowSizeRoundTrips() {
        let s = settings()
        s.windowSize = CGSize(width: 560, height: 700)
        XCTAssertEqual(s.windowSize, CGSize(width: 560, height: 700))
    }

    func testWindowSizeBelowTheMinimumIsRejected() {
        let s = settings()
        s.windowSize = CGSize(width: 100, height: 100)
        XCTAssertNil(s.windowSize)
    }

    func testSettingANonFiniteSizeClearsItInstead() {
        let s = settings()
        s.windowSize = CGSize(width: 400, height: 400)
        s.windowSize = CGSize(width: CGFloat.nan, height: 400)
        XCTAssertNil(s.windowSize)
    }

    func testSettingNilClearsAPreviouslySavedWindowSize() {
        let s = settings()
        s.windowSize = CGSize(width: 400, height: 400)
        s.windowSize = nil
        XCTAssertNil(s.windowSize)
    }
}
#endif
