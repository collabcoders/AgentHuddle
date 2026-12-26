#if canImport(HuddleCore)
import HuddleCore
#else
@testable import Agent_Huddle
#endif
import XCTest

final class LaunchRulesTests: XCTestCase {
    func testANormalLaunchOpensThePanel() {
        XCTAssertEqual(LaunchRules.mode(environment: [:]), .normal(opensPanel: true))
        XCTAssertEqual(LaunchRules.mode(environment: ["HUDDLE_DEMO": "question"]), .normal(opensPanel: true))
    }

    func testABackgroundLaunchKeepsThePanelClosed() {
        XCTAssertEqual(LaunchRules.mode(environment: ["HUDDLE_BACKGROUND": "1"]), .normal(opensPanel: false))
    }

    func testCIAndTheTestHostStayInvisible() {
        for key in ["HUDDLE_CI_HEADLESS", "XCTestConfigurationFilePath", "XCTestBundlePath", "XCTestSessionIdentifier"] {
            XCTAssertEqual(LaunchRules.mode(environment: [key: "x"]), .headless, key)
        }
    }

    func testSnapshotsWinOverHeadless() {
        XCTAssertEqual(
            LaunchRules.mode(environment: ["HUDDLE_SNAPSHOT_DIR": "/tmp/s", "HUDDLE_CI_HEADLESS": "1"]),
            .snapshots(directory: "/tmp/s")
        )
    }
}
