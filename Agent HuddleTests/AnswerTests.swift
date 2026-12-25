#if canImport(HuddleCore)
import HuddleCore
#else
@testable import Agent_Huddle
#endif
import XCTest

/// Owned by the answer lane. Empty on purpose: the scaffold only wires up `Core/Answer`
/// (`/api/ws` frame building) and `App/Answer` call sites; the answer lane fills this suite in.
final class AnswerTests: XCTestCase {
}
