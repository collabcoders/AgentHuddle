import XCTest
#if canImport(HuddleCore)
@testable import HuddleCore
#else
@testable import Agent_Huddle
#endif

/// Lane `prompts`: `PromptRules` on both platforms, `PromptWatcher` on the Mac.
final class PromptTests: XCTestCase {}
