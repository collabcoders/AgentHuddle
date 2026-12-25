#if canImport(HuddleCore)
import HuddleCore
#else
@testable import Agent_Huddle
#endif
import XCTest

/// Owned by the auth lane. Empty on purpose: the scaffold only wires up `Core/Auth` (PKCE,
/// authorize URL, token expiry) and `App/Auth`/`UI/Settings` call sites; the auth lane fills
/// this suite in.
final class AuthTests: XCTestCase {
}
