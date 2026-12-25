#if canImport(HuddleCore)
import HuddleCore
#else
@testable import Agent_Huddle
#endif
import XCTest

/// Owned by the requests lane. Empty on purpose: the scaffold only wires up `RequestRules`'s
/// signatures and call sites (`UI/Requests/*`); the requests lane fills this suite in.
final class RequestRulesTests: XCTestCase {
}
