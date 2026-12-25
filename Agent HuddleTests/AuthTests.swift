#if canImport(HuddleCore)
import HuddleCore
#else
@testable import Agent_Huddle
#endif
import XCTest

/// Owned by the auth lane; seeded with real coverage of the round-2 sign-in facts (item D):
/// `authorizeURL`'s `state` parameter, and that `challenge(for:)` throws rather than looking
/// finished. The auth lane extends this suite with `App/Auth`/`UI/Settings` coverage.
final class AuthTests: XCTestCase {
    func testAuthorizeURLIncludesChallengeMethodRedirectAndState() throws {
        let url = try XCTUnwrap(PKCE.authorizeURL(
            baseURL: URL(string: "https://dash.example")!, challenge: "abc", redirectPort: 54321, state: "xyz"
        ))
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        let items = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value) })
        XCTAssertEqual(items["code_challenge"], "abc")
        XCTAssertEqual(items["code_challenge_method"], "S256")
        XCTAssertEqual(items["redirect_uri"], "http://127.0.0.1:54321/callback")
        XCTAssertEqual(items["state"], "xyz")
        XCTAssertEqual(url.path, "/auth/native/authorize")
    }

    func testChallengeThrowsRatherThanLookingFinished() {
        XCTAssertThrowsError(try PKCE.challenge(for: "verifier")) {
            XCTAssertEqual($0 as? PKCEError, .challengeNotImplemented)
        }
    }

    func testMakeVerifierLengthAndCharset() {
        let verifier = PKCE.makeVerifier(length: 50)
        XCTAssertEqual(verifier.count, 50)
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        XCTAssertTrue(verifier.unicodeScalars.allSatisfy { allowed.contains($0) })
    }
}
