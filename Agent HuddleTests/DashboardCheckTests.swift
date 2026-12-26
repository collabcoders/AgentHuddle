#if canImport(HuddleCore)
import HuddleCore
#else
import AppKit
@testable import Agent_Huddle
#endif
import XCTest

final class DashboardCheckTests: XCTestCase {
    func testARealDashboardSupportsSignIn() {
        let body = Data(#"{"version":"1.1.1","auth_flows":["cookie","native_pkce"],"auth_required":true}"#.utf8)
        XCTAssertTrue(DashboardCheck.supportsSignIn(statusCode: 200, data: body))
    }

    func testAnythingElseDoesNot() {
        XCTAssertFalse(DashboardCheck.supportsSignIn(statusCode: 502, data: Data("Bad gateway".utf8)))
        XCTAssertFalse(DashboardCheck.supportsSignIn(statusCode: 200, data: Data("<html>right back</html>".utf8)))
        XCTAssertFalse(DashboardCheck.supportsSignIn(statusCode: 200, data: Data(#"{"auth_flows":["cookie"]}"#.utf8)))
        XCTAssertFalse(DashboardCheck.supportsSignIn(statusCode: 200, data: Data(#"{"status":"ok"}"#.utf8)))
    }

    #if !canImport(HuddleCore)
    @MainActor
    func testTheEditMenuCarriesTheStandardShortcuts() throws {
        let edit = try XCTUnwrap(EditMenu.make().items.last?.submenu)
        let expected: [(String, Selector)] = [
            ("x", #selector(NSText.cut(_:))), ("c", #selector(NSText.copy(_:))),
            ("v", #selector(NSText.paste(_:))), ("a", #selector(NSText.selectAll(_:))),
        ]
        for (key, action) in expected {
            let item = try XCTUnwrap(edit.items.first { $0.keyEquivalent == key }, key)
            XCTAssertEqual(item.action, action, key)
            XCTAssertEqual(item.keyEquivalentModifierMask, .command, key)
        }
    }
    #endif
}
