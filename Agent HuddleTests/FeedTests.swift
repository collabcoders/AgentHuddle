#if canImport(HuddleCore)
import HuddleCore
#else
@testable import Agent_Huddle
#endif
import XCTest

/// Owned by the feed lane. Empty on purpose: the scaffold only wires up `Core/Feed` (client,
/// staleness) and `GroupingRules` signatures and call sites; the feed lane fills this suite in.
final class FeedTests: XCTestCase {
}
