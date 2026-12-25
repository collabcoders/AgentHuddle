#if canImport(HuddleCore)
import HuddleCore
#else
@testable import Agent_Huddle
#endif
import XCTest

/// Owned by the detail lane. Empty on purpose: the scaffold only wires up `DetailText`'s
/// signatures and call sites (`UI/Detail/*`); the detail lane fills this suite in.
final class DetailTextTests: XCTestCase {
}
