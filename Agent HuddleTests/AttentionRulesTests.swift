#if canImport(HuddleCore)
import HuddleCore
#else
@testable import Agent_Huddle
#endif
import XCTest

/// Owned by the shell lane. `AttentionRules` is the pure brain behind `App/Shell/*`: when to
/// sound, when to notify instead of opening the panel, and what a notification may show.
final class AttentionRulesTests: XCTestCase {
    // MARK: Fixtures

    private func makeRequest(id: String = "r1", agentId: String = "a1", kind: RequestKind = .permission, summary: String = "Bash: ls", question: String? = nil) -> HuddleRequest {
        HuddleRequest(id: id, agentId: agentId, kind: kind, summary: summary, detail: nil,
                      choices: ["once", "deny"], question: question, multiSelect: false, hasJobs: false,
                      sessionId: "s", executionGeneration: 1, createdAt: 0)
    }

    private func makeAgent(id: String = "a1", requests: [HuddleRequest] = []) -> HuddleAgent {
        HuddleAgent(id: id, groupId: "g", role: .developer, title: id, statusLine: "", state: requests.isEmpty ? .working : .needsPermission,
                    progress: nil, steps: [], terminal: nil, slackUrl: nil, requests: requests, updatedAt: 0)
    }

    private func makeFeed(agents: [HuddleAgent]) -> HuddleFeed {
        HuddleFeed(version: 1, generatedAt: 0, groups: [HuddleGroup(id: "g", title: "G", slackUrl: nil, agents: agents)])
    }

    // MARK: needsAttention

    func testNeedsAttentionFalseWhenNoRequestsAnywhere() {
        let feed = makeFeed(agents: [makeAgent(requests: [])])
        XCTAssertFalse(AttentionRules.needsAttention(feed))
    }

    func testNeedsAttentionFalseForEmptyFeed() {
        XCTAssertFalse(AttentionRules.needsAttention(HuddleFeed(version: 1, generatedAt: 0, groups: [])))
    }

    func testNeedsAttentionTrueWhenAnyAgentHasAnOpenRequest() {
        let feed = makeFeed(agents: [makeAgent(id: "a1", requests: []), makeAgent(id: "a2", requests: [makeRequest()])])
        XCTAssertTrue(AttentionRules.needsAttention(feed))
    }

    // MARK: shouldPlaySound (rising edge only — never twice for the same event)

    func testShouldPlaySoundOnlyOnRisingEdge() {
        XCTAssertTrue(AttentionRules.shouldPlaySound(previouslyNeeded: false, nowNeeds: true, soundOn: true))
        XCTAssertFalse(AttentionRules.shouldPlaySound(previouslyNeeded: true, nowNeeds: true, soundOn: true), "still the same open request — no replay")
        XCTAssertFalse(AttentionRules.shouldPlaySound(previouslyNeeded: false, nowNeeds: false, soundOn: true))
        XCTAssertFalse(AttentionRules.shouldPlaySound(previouslyNeeded: true, nowNeeds: false, soundOn: true), "attention cleared, not newly needed")
    }

    func testShouldPlaySoundNeverWhenSoundOff() {
        XCTAssertFalse(AttentionRules.shouldPlaySound(previouslyNeeded: false, nowNeeds: true, soundOn: false))
    }

    // MARK: shouldNotify (menu bar hidden only)

    func testShouldNotifyOnlyWhenMenuBarHidden() {
        XCTAssertTrue(AttentionRules.shouldNotify(menuBarVisible: false, nowNeeds: true))
        XCTAssertFalse(AttentionRules.shouldNotify(menuBarVisible: true, nowNeeds: true))
    }

    func testShouldNotifyNeverWhenNothingIsNeeded() {
        XCTAssertFalse(AttentionRules.shouldNotify(menuBarVisible: false, nowNeeds: false))
    }

    // MARK: soundToPlay (one sound per poll, needs-you wins, off means silent)

    func testSoundToPlayNilWhenNothingHappened() {
        XCTAssertNil(AttentionRules.soundToPlay(newRequestCount: 0, finishedAgentCount: 0, soundOn: true))
    }

    func testSoundToPlayNilWhenSoundIsOffEvenWithEvents() {
        XCTAssertNil(AttentionRules.soundToPlay(newRequestCount: 3, finishedAgentCount: 2, soundOn: false))
    }

    func testSoundToPlayNeedsYouForOneOrSeveralNewRequestsInOnePoll() {
        XCTAssertEqual(AttentionRules.soundToPlay(newRequestCount: 1, finishedAgentCount: 0, soundOn: true), .needsYou)
        XCTAssertEqual(AttentionRules.soundToPlay(newRequestCount: 5, finishedAgentCount: 0, soundOn: true), .needsYou, "several in one poll — still one decision")
    }

    func testSoundToPlayFinishedWhenOnlyAgentsFinished() {
        XCTAssertEqual(AttentionRules.soundToPlay(newRequestCount: 0, finishedAgentCount: 1, soundOn: true), .finished)
        XCTAssertEqual(AttentionRules.soundToPlay(newRequestCount: 0, finishedAgentCount: 4, soundOn: true), .finished)
    }

    func testSoundToPlayNeedsYouWinsOverFinishedInTheSamePoll() {
        XCTAssertEqual(AttentionRules.soundToPlay(newRequestCount: 1, finishedAgentCount: 1, soundOn: true), .needsYou)
    }

    // MARK: notificationBody (never the full command; a question is capped too, item 7)

    func testNotificationBodyTruncatesLongPermissionCommandTo80CharactersEndingInEllipsis() {
        let longCommand = "Bash: " + String(repeating: "x", count: 200)
        let request = makeRequest(kind: .permission, summary: longCommand)
        let body = AttentionRules.notificationBody(for: request)
        XCTAssertEqual(body.count, AttentionRules.maxNotificationBodyCharacters)
        XCTAssertEqual(body, String(longCommand.prefix(79)) + "…")
    }

    func testNotificationBodyLeavesShortPermissionCommandUntouched() {
        let request = makeRequest(kind: .permission, summary: "Bash: ls -la")
        XCTAssertEqual(AttentionRules.notificationBody(for: request), "Bash: ls -la")
    }

    func testNotificationBodyTruncatesUnknownKindTooSinceItCarriesACommandShapedSummary() {
        let longCommand = String(repeating: "y", count: 150)
        let request = makeRequest(kind: .unknown, summary: longCommand)
        XCTAssertEqual(AttentionRules.notificationBody(for: request).count, 80)
    }

    func testNotificationBodyTruncatesALongQuestionTooEndingInEllipsis() {
        // Item 7: a question used to show in full, unbounded — it must be capped the same as a
        // command so a notification can never carry more than 80 characters of anything.
        let longQuestion = String(repeating: "Which option? ", count: 10)
        let request = makeRequest(kind: .question, summary: "short", question: longQuestion)
        let body = AttentionRules.notificationBody(for: request)
        XCTAssertEqual(body.count, 80)
        XCTAssertTrue(body.hasSuffix("…"))
    }

    func testNotificationBodyLeavesAShortQuestionUntouched() {
        let request = makeRequest(kind: .question, summary: "short", question: "Pick one?")
        XCTAssertEqual(AttentionRules.notificationBody(for: request), "Pick one?")
    }

    func testNotificationBodyFallsBackToSummaryWhenQuestionTextIsNil() {
        let request = makeRequest(kind: .question, summary: "fallback", question: nil)
        XCTAssertEqual(AttentionRules.notificationBody(for: request), "fallback")
    }

    // MARK: idsToWithdraw (removeAnswered: no-op when nothing was posted)

    func testIdsToWithdrawEmptyWhenNothingWasEverPosted() {
        XCTAssertTrue(AttentionRules.idsToWithdraw(delivered: [], stillOpenRequestIds: ["r1"]).isEmpty)
    }

    func testIdsToWithdrawDropsOnlyTheOnesNoLongerOpen() {
        let result = AttentionRules.idsToWithdraw(delivered: ["r1", "r2"], stillOpenRequestIds: ["r2"])
        XCTAssertEqual(result, ["r1"])
    }

    func testIdsToWithdrawEmptyWhenEverythingStillOpen() {
        XCTAssertTrue(AttentionRules.idsToWithdraw(delivered: ["r1"], stillOpenRequestIds: ["r1"]).isEmpty)
    }
}

#if canImport(HuddleCore)
// Linux: `App/Shell/Notifier.swift` uses AppKit/UserNotifications, neither of which exist here —
// this suite only runs via Xcode on macOS (the CorePackage target never compiles this file's
// Mac-only body below).
#else
import UserNotifications

/// Records every call `Notifier` makes; holds the `requestAuthorization` completion handler
/// instead of calling it, so a test controls exactly when the "grant" arrives — never touches
/// the real `UNUserNotificationCenter` (round-3 item 5: no real network, sound, or system
/// notification prompt from these tests).
private final class FakeNotificationCenter: NotificationCentering {
    private(set) var addedRequests: [UNNotificationRequest] = []
    private(set) var removedIdentifiers: [[String]] = []
    private(set) var authorizationRequests = 0
    var authorizationCompletion: ((Bool, Error?) -> Void)?

    func requestAuthorization(options: UNAuthorizationOptions, completionHandler: @escaping (Bool, Error?) -> Void) {
        authorizationRequests += 1
        authorizationCompletion = completionHandler
    }

    func add(_ request: UNNotificationRequest, withCompletionHandler completionHandler: ((Error?) -> Void)?) {
        addedRequests.append(request)
    }

    func removeDeliveredNotifications(withIdentifiers identifiers: [String]) {
        removedIdentifiers.append(identifiers)
    }
}

/// Round-3 item 5: `Notifier` queues while permission is being asked, posts everything queued
/// once granted, drops everything once refused, and drops a queued one `removeAnswered`
/// withdraws. Every `HuddleStore` here is constructed on `AppSettings.throwawaySuite()` (never
/// `.standard`), so none of this touches the owner's real `UserDefaults` either.
@MainActor
final class NotifierTests: XCTestCase {
    private func makeRequest(id: String, agentId: String = "a1") -> HuddleRequest {
        HuddleRequest(id: id, agentId: agentId, kind: .permission, summary: "Bash: ls", detail: nil,
                      choices: ["once", "deny"], question: nil, multiSelect: false, hasJobs: false,
                      sessionId: "s", executionGeneration: 1, createdAt: 0)
    }

    private func makeStore() -> HuddleStore {
        HuddleStore(settings: AppSettings(suite: AppSettings.throwawaySuite()))
    }

    func testSecondNotificationQueuesWhileTheFirstGrantIsStillPendingThenBothPostOnGrant() async {
        let center = FakeNotificationCenter()
        let notifier = Notifier(store: makeStore(), openAgent: { _ in }, centerProvider: { center })

        notifier.notify(makeRequest(id: "r1"))
        XCTAssertEqual(center.authorizationRequests, 1)
        XCTAssertTrue(center.addedRequests.isEmpty, "the first notification must wait for the grant, never post immediately")

        // A second request arrives while the OS dialog from the first is still open.
        notifier.notify(makeRequest(id: "r2"))
        XCTAssertEqual(center.authorizationRequests, 1, "never asks a second time")
        XCTAssertTrue(center.addedRequests.isEmpty, "queued, not posted ahead of the grant and lost")

        // The flush runs inside `Task { @MainActor in ... }` (hopping off whatever thread
        // `requestAuthorization`'s real completion handler calls back on) — never synchronous
        // even when, as here, it's triggered from the MainActor already; give it a turn.
        center.authorizationCompletion?(true, nil)
        try? await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(Set(center.addedRequests.map(\.identifier)), ["r1", "r2"])
    }

    func testNoNotificationsEverPostOncePermissionIsRefused() async {
        let center = FakeNotificationCenter()
        let notifier = Notifier(store: makeStore(), openAgent: { _ in }, centerProvider: { center })

        notifier.notify(makeRequest(id: "r1"))
        notifier.notify(makeRequest(id: "r2"))
        center.authorizationCompletion?(false, nil)
        try? await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertTrue(center.addedRequests.isEmpty, "none posted once refused")

        // A third notification after the refusal never asks again and never posts.
        notifier.notify(makeRequest(id: "r3"))
        XCTAssertEqual(center.authorizationRequests, 1)
        XCTAssertTrue(center.addedRequests.isEmpty)
    }

    func testRemoveAnsweredDropsAQueuedNotificationBeforeTheGrantArrives() async {
        let center = FakeNotificationCenter()
        let store = makeStore()
        let notifier = Notifier(store: store, openAgent: { _ in }, centerProvider: { center })
        let request = makeRequest(id: "r1")
        let askingAgent = HuddleAgent(id: "a1", groupId: "g", role: .developer, title: "a1", statusLine: "",
                                      state: .needsPermission, progress: nil, steps: [], terminal: nil,
                                      slackUrl: nil, requests: [request], updatedAt: 0)
        store.feed = HuddleFeed(version: 1, generatedAt: 0, groups: [HuddleGroup(id: "g", title: "G", slackUrl: nil, agents: [askingAgent])])

        notifier.notify(request)
        XCTAssertEqual(center.authorizationRequests, 1)

        // Answered elsewhere (e.g. Slack) before the grant ever arrived.
        let settledAgent = HuddleAgent(id: "a1", groupId: "g", role: .developer, title: "a1", statusLine: "",
                                       state: .working, progress: nil, steps: [], terminal: nil,
                                       slackUrl: nil, requests: [], updatedAt: 0)
        store.feed = HuddleFeed(version: 1, generatedAt: 0, groups: [HuddleGroup(id: "g", title: "G", slackUrl: nil, agents: [settledAgent])])
        notifier.removeAnswered()

        center.authorizationCompletion?(true, nil)
        try? await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertTrue(center.addedRequests.isEmpty, "a request answered while still queued must never post once granted")
    }
}
#endif
