#if canImport(HuddleCore)
import HuddleCore
#else
@testable import Agent_Huddle
#endif
import XCTest

/// Owned by the shell lane. Empty on purpose: the scaffold only wires up `AttentionRules`'s
/// signatures and call sites (`App/Shell/*`); the shell lane fills this suite in.
final class AttentionRulesTests: XCTestCase {
}
