#if canImport(HuddleCore)
import HuddleCore
#else
@testable import Agent_Huddle
#endif
import XCTest

/// Owned by the list lane. Empty on purpose: the scaffold only wires up `RowText`'s signatures
/// and call sites (`UI/List/*`); the list lane fills this suite in.
final class RowTextTests: XCTestCase {
}
