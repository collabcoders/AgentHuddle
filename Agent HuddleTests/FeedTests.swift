#if canImport(HuddleCore)
import HuddleCore
#else
@testable import Agent_Huddle
#endif
import XCTest

/// Owned by the feed lane; covers `GroupingRules` (dismissal, ordering, done-earlier) and
/// `Core/Feed` (`FeedClient` error mapping, `RedirectPolicy`, `FeedResponseRules`,
/// `FeedStaleness`).
final class FeedTests: XCTestCase {
    private func agent(
        id: String, state: AgentState, requests: [HuddleRequest] = [], updatedAt: Double = 0,
        workingSince: Double? = nil
    ) -> HuddleAgent {
        HuddleAgent(id: id, groupId: "g", role: .developer, title: id, statusLine: "", state: state,
                    progress: nil, steps: [], terminal: nil, slackUrl: nil, requests: requests,
                    updatedAt: updatedAt, workingSince: workingSince)
    }

    private func request(id: String, agentId: String, createdAt: Double = 0) -> HuddleRequest {
        HuddleRequest(id: id, agentId: agentId, kind: .permission, summary: "Bash: x", detail: nil,
                      choices: ["once", "deny"], question: nil, multiSelect: false, hasJobs: false,
                      sessionId: "s", executionGeneration: 1, createdAt: createdAt)
    }

    // MARK: - GroupingRules: dismissal keyed on workingSince, not updatedAt

    func testDismissedAgentDisappearsImmediately() {
        let a = agent(id: "a1", state: .working, updatedAt: 100, workingSince: 100)
        XCTAssertTrue(GroupingRules.isDismissed(a, dismissedAt: ["a1": 100]))
    }

    func testDismissedAgentReturnsOnceWorkingAfterDismissal() {
        // A genuinely NEW stretch of work (workingSince later than the cross-off time) brings it
        // back, even though updatedAt (which moves on every step) says nothing useful here.
        let a = agent(id: "a1", state: .working, updatedAt: 9999, workingSince: 150)
        XCTAssertFalse(GroupingRules.isDismissed(a, dismissedAt: ["a1": 100]))
    }

    func testUpdatedAtAloneNoLongerBringsBackADismissedRow() {
        // The bug this round fixes: updatedAt moves on every step of ongoing work, so a working
        // agent crossed off used to come straight back on the very next poll. workingSince (the
        // start of the CURRENT stretch) predates the cross-off here, so it must stay hidden.
        let a = agent(id: "a1", state: .working, updatedAt: 9999, workingSince: 50)
        XCTAssertTrue(GroupingRules.isDismissed(a, dismissedAt: ["a1": 100]))
    }

    func testDismissedAgentWithNilWorkingSinceStaysHidden() {
        let a = agent(id: "a1", state: .idle, updatedAt: 9999, workingSince: nil)
        XCTAssertTrue(GroupingRules.isDismissed(a, dismissedAt: ["a1": 100]))
    }

    func testDismissedAgentReturnsWithAnOpenRequest() {
        let a = agent(id: "a1", state: .idle, requests: [request(id: "r1", agentId: "a1")], updatedAt: 50)
        XCTAssertFalse(GroupingRules.isDismissed(a, dismissedAt: ["a1": 100]))
    }

    func testDismissedIdleAgentStaysHidden() {
        let a = agent(id: "a1", state: .idle, updatedAt: 50)
        XCTAssertTrue(GroupingRules.isDismissed(a, dismissedAt: ["a1": 100]))
    }

    func testVisibleAgentsFiltersTeamScreenToo() {
        let group = HuddleGroup(id: "g1", title: "G", slackUrl: nil, agents: [
            agent(id: "pm", state: .working, updatedAt: 10, workingSince: 10),
            agent(id: "dev", state: .idle, updatedAt: 10),
        ])
        let visible = GroupingRules.visibleAgents(group, dismissedAt: ["dev": 100])
        XCTAssertEqual(visible.map(\.id), ["pm"])
    }

    func testGroupHiddenWhenEveryAgentIndividuallyDismissed() {
        let group = HuddleGroup(id: "g1", title: "G", slackUrl: nil, agents: [agent(id: "pm", state: .idle, updatedAt: 10)])
        let feed = HuddleFeed(version: 1, generatedAt: 0, groups: [group])
        XCTAssertTrue(GroupingRules.visibleGroups(feed, dismissedAt: ["pm": 100]).isEmpty)
    }

    func testGroupCrossedOffReturnsWhenAnyMemberWorksAgainSinceDismissal() {
        // Group itself crossed off at 100; the PM never did anything new, but the dev started a
        // fresh stretch of work at 150 — "any member" brings the whole group back.
        let group = HuddleGroup(id: "g1", title: "G", slackUrl: nil, agents: [
            agent(id: "pm", state: .idle, updatedAt: 10),
            agent(id: "dev", state: .working, updatedAt: 9999, workingSince: 150),
        ])
        let feed = HuddleFeed(version: 1, generatedAt: 0, groups: [group])
        XCTAssertEqual(GroupingRules.visibleGroups(feed, dismissedAt: ["g1": 100]).map(\.id), ["g1"])
    }

    func testGroupCrossedOffStaysHiddenWhenNoMemberHasRestartedWork() {
        let group = HuddleGroup(id: "g1", title: "G", slackUrl: nil, agents: [
            agent(id: "pm", state: .idle, updatedAt: 9999),
            agent(id: "dev", state: .working, updatedAt: 9999, workingSince: 50),
        ])
        let feed = HuddleFeed(version: 1, generatedAt: 0, groups: [group])
        XCTAssertTrue(GroupingRules.visibleGroups(feed, dismissedAt: ["g1": 100]).isEmpty)
    }

    func testEmptyAgentsGroupNeverAppearsAndNothingIndexesIntoIt() {
        let empty = HuddleGroup(id: "empty", title: "Empty", slackUrl: nil, agents: [])
        let feed = HuddleFeed(version: 1, generatedAt: 0, groups: [empty])
        XCTAssertTrue(GroupingRules.visibleGroups(feed, dismissedAt: [:]).isEmpty)
        XCTAssertTrue(GroupingRules.orderedGroups(feed, dismissedAt: [:]).isEmpty)
        XCTAssertTrue(GroupingRules.doneEarlierGroups([empty], now: 100_000).isEmpty)
        XCTAssertTrue(GroupingRules.recentGroups([empty], now: 100_000).isEmpty)
    }

    // MARK: - Ordering: asking (oldest first), working, failed, idle, done; stable within a bucket

    func testOrderedGroupsPutsAttentionFirst() {
        let quiet = HuddleGroup(id: "quiet", title: "Quiet", slackUrl: nil, agents: [agent(id: "a1", state: .working, updatedAt: 0, workingSince: 0)])
        let asking = HuddleGroup(id: "asking", title: "Asking", slackUrl: nil,
                                  agents: [agent(id: "a2", state: .needsPermission, requests: [request(id: "r1", agentId: "a2")])])
        let feed = HuddleFeed(version: 1, generatedAt: 0, groups: [quiet, asking])
        XCTAssertEqual(GroupingRules.orderedGroups(feed, dismissedAt: [:]).map(\.id), ["asking", "quiet"])
    }

    func testOrderedGroupsFullBucketOrder() {
        let done = HuddleGroup(id: "done", title: "D", slackUrl: nil, agents: [agent(id: "a-done", state: .done, updatedAt: 0)])
        let idle = HuddleGroup(id: "idle", title: "I", slackUrl: nil, agents: [agent(id: "a-idle", state: .idle, updatedAt: 0)])
        let failed = HuddleGroup(id: "failed", title: "F", slackUrl: nil, agents: [agent(id: "a-failed", state: .failed, updatedAt: 0)])
        let working = HuddleGroup(id: "working", title: "W", slackUrl: nil, agents: [agent(id: "a-working", state: .working, updatedAt: 0, workingSince: 0)])
        let asking = HuddleGroup(id: "asking", title: "A", slackUrl: nil,
                                  agents: [agent(id: "a-asking", state: .needsPermission, requests: [request(id: "r1", agentId: "a-asking")])])
        // Deliberately shuffled input order to prove the bucket decides, not feed order.
        let feed = HuddleFeed(version: 1, generatedAt: 0, groups: [done, idle, failed, working, asking])
        XCTAssertEqual(
            GroupingRules.orderedGroups(feed, dismissedAt: [:]).map(\.id),
            ["asking", "working", "failed", "idle", "done"]
        )
    }

    func testOrderedGroupsAskingBucketOrdersByOldestRequestFirst() {
        let newer = HuddleGroup(id: "newer", title: "N", slackUrl: nil,
                                 agents: [agent(id: "a1", state: .needsPermission, requests: [request(id: "r1", agentId: "a1", createdAt: 200)])])
        let older = HuddleGroup(id: "older", title: "O", slackUrl: nil,
                                 agents: [agent(id: "a2", state: .needsPermission, requests: [request(id: "r2", agentId: "a2", createdAt: 50)])])
        let feed = HuddleFeed(version: 1, generatedAt: 0, groups: [newer, older])
        XCTAssertEqual(GroupingRules.orderedGroups(feed, dismissedAt: [:]).map(\.id), ["older", "newer"])
    }

    func testOrderedGroupsDoesNotReorderWithinABucketWhenNothingChanged() {
        let w1 = HuddleGroup(id: "w1", title: "W1", slackUrl: nil, agents: [agent(id: "a1", state: .working, updatedAt: 0, workingSince: 0)])
        let w2 = HuddleGroup(id: "w2", title: "W2", slackUrl: nil, agents: [agent(id: "a2", state: .working, updatedAt: 0, workingSince: 0)])
        let feed = HuddleFeed(version: 1, generatedAt: 0, groups: [w1, w2])
        let first = GroupingRules.orderedGroups(feed, dismissedAt: [:]).map(\.id)
        let second = GroupingRules.orderedGroups(feed, dismissedAt: [:]).map(\.id)
        XCTAssertEqual(first, ["w1", "w2"])
        XCTAssertEqual(first, second)
    }

    // MARK: - Done earlier

    func testDoneEarlierAndRecentGroupsPartitionByThreshold() {
        let recent = HuddleGroup(id: "recent", title: "R", slackUrl: nil, agents: [agent(id: "a1", state: .done, updatedAt: 9000)])
        let old = HuddleGroup(id: "old", title: "O", slackUrl: nil, agents: [agent(id: "a2", state: .done, updatedAt: 0)])
        let groups = [recent, old]
        XCTAssertEqual(GroupingRules.doneEarlierGroups(groups, now: 9000).map(\.id), ["old"])
        XCTAssertEqual(GroupingRules.recentGroups(groups, now: 9000).map(\.id), ["recent"])
    }

    func testDoneEarlierAcceptsIdleToo() {
        let idleOld = HuddleGroup(id: "idle-old", title: "I", slackUrl: nil, agents: [agent(id: "a1", state: .idle, updatedAt: 0)])
        XCTAssertEqual(GroupingRules.doneEarlierGroups([idleOld], now: 9000).map(\.id), ["idle-old"])
    }

    func testFailedGroupNeverCollapsesIntoDoneEarlier() {
        let failedOld = HuddleGroup(id: "failed-old", title: "F", slackUrl: nil, agents: [agent(id: "a1", state: .failed, updatedAt: 0)])
        XCTAssertTrue(GroupingRules.doneEarlierGroups([failedOld], now: 9000).isEmpty)
    }

    func testDoneEarlierUsesTheLatestChangeAcrossTheWholeGroup() {
        // One agent finished long ago, the other just now: the group as a whole changed
        // recently, so it must NOT collapse yet.
        let mixed = HuddleGroup(id: "mixed", title: "M", slackUrl: nil, agents: [
            agent(id: "a1", state: .done, updatedAt: 0),
            agent(id: "a2", state: .idle, updatedAt: 8999),
        ])
        XCTAssertTrue(GroupingRules.doneEarlierGroups([mixed], now: 9000).isEmpty)
    }

    // MARK: - RedirectPolicy: the Bearer token never follows a cross-host redirect

    func testRedirectPolicyAllowsSameHost() {
        let original = URL(string: "https://dash.example.com/api/plugins/huddle/feed")!
        let redirected = URL(string: "https://dash.example.com/login?next=/feed")!
        XCTAssertTrue(RedirectPolicy.mayFollow(from: original, to: redirected))
    }

    func testRedirectPolicyBlocksDifferentHost() {
        let original = URL(string: "https://dash.example.com/api/plugins/huddle/feed")!
        let redirected = URL(string: "https://evil.example.net/steal")!
        XCTAssertFalse(RedirectPolicy.mayFollow(from: original, to: redirected))
    }

    func testRedirectPolicyBlocksWhenEitherHostIsMissing() {
        let original = URL(string: "https://dash.example.com/feed")!
        let redirected = URL(string: "/relative-no-host")!
        XCTAssertFalse(RedirectPolicy.mayFollow(from: original, to: redirected))
    }

    func testRedirectPolicyBlocksHttpsToHttpOnSameHost() {
        // Round-3 item 3: this used to be ALLOWED (host-only check) — a redirect downgrading
        // from https to http would carry the Bearer token in clear text.
        let original = URL(string: "https://dash.example.com/api/plugins/huddle/feed")!
        let redirected = URL(string: "http://dash.example.com/api/plugins/huddle/feed")!
        XCTAssertFalse(RedirectPolicy.mayFollow(from: original, to: redirected))
    }

    func testRedirectPolicyBlocksDifferentPortOnSameHost() {
        let original = URL(string: "https://dash.example.com:8443/feed")!
        let redirected = URL(string: "https://dash.example.com/feed")!
        XCTAssertFalse(RedirectPolicy.mayFollow(from: original, to: redirected))
    }

    func testRedirectPolicyAllowsHttpToHttpsOnLoopback() {
        let original = URL(string: "http://127.0.0.1:9119/callback")!
        let redirected = URL(string: "https://127.0.0.1:9119/callback")!
        XCTAssertTrue(RedirectPolicy.mayFollow(from: original, to: redirected))
    }

    func testRedirectPolicyBlocksHttpToHttpsOffLoopback() {
        let original = URL(string: "http://dash.example.com/feed")!
        let redirected = URL(string: "https://dash.example.com/feed")!
        XCTAssertFalse(RedirectPolicy.mayFollow(from: original, to: redirected))
    }

    func testRedirectPolicyBlocksHttpsToHttpOnLoopback() {
        // The loopback exception is ONE direction only (http -> https); the reverse must still
        // be blocked, same as off loopback.
        let original = URL(string: "https://127.0.0.1:9119/callback")!
        let redirected = URL(string: "http://127.0.0.1:9119/callback")!
        XCTAssertFalse(RedirectPolicy.mayFollow(from: original, to: redirected))
    }

    // MARK: - FeedResponseRules: HTML (login page) never treated as a decoding error

    func testLooksLikeHTMLByContentType() {
        XCTAssertTrue(FeedResponseRules.looksLikeHTML(contentType: "text/html; charset=utf-8", data: Data()))
    }

    func testLooksLikeHTMLBySniffingBodyWhenMislabeled() {
        let body = Data("<!DOCTYPE html><html><body>Sign in</body></html>".utf8)
        XCTAssertTrue(FeedResponseRules.looksLikeHTML(contentType: "application/octet-stream", data: body))
    }

    func testRealFeedJSONIsNotMistakenForHTML() {
        let body = Data("{\"version\":1,\"generated_at\":0,\"groups\":[]}".utf8)
        XCTAssertFalse(FeedResponseRules.looksLikeHTML(contentType: "application/json", data: body))
    }

    // MARK: - FeedClient: status/body -> FeedClientError mapping

    private struct FakeTransport: HTTPTransport {
        enum Step {
            case response(TransportResponse)
            case networkFailure
        }
        var steps: [Step]
        // One counter PER FakeTransport instance (a reference type held via `let`, so the value
        // of this struct can still be `Sendable`'s only real constraint — no state leaks between
        // tests the way a `static` counter keyed by URL would).
        private let callCount = CallCount()

        func get(_ url: URL, bearerToken: String) async throws -> TransportResponse {
            let index = min(callCount.incrementAndGet(), steps.count - 1)
            switch steps[index] {
            case .response(let response): return response
            case .networkFailure: throw FakeNetworkError()
            }
        }

        final class CallCount: @unchecked Sendable {
            private let lock = NSLock()
            private var count = -1
            func incrementAndGet() -> Int {
                lock.lock(); defer { lock.unlock() }
                count += 1
                return count
            }
        }
    }

    /// A transport failure that has nothing to do with the real `URLSessionTransportError`
    /// (App-layer, Mac-only, not part of the Linux `HuddleCore` package these tests build
    /// against) — any thrown error maps to `.networkError` the same way.
    private struct FakeNetworkError: Error {}

    private func jsonResponse(_ json: String, statusCode: Int = 200, contentType: String = "application/json") -> TransportResponse {
        TransportResponse(statusCode: statusCode, data: Data(json.utf8), contentType: contentType)
    }

    private let baseURL = URL(string: "https://dash.example.com")!

    func testFetchSucceedsAndDecodesTheFeed() async throws {
        let transport = FakeTransport(steps: [.response(jsonResponse("{\"version\":1,\"generated_at\":42,\"groups\":[]}"))])
        let client = FeedClient(baseURL: baseURL, transport: transport, tokenProvider: { "token" })
        let feed = try await client.fetch()
        XCTAssertEqual(feed.generatedAt, 42)
        XCTAssertTrue(feed.groups.isEmpty)
    }

    func test401RetriesOnceWithAFreshTokenThenSucceeds() async throws {
        let transport = FakeTransport(steps: [
            .response(TransportResponse(statusCode: 401, data: Data(), contentType: nil)),
            .response(jsonResponse("{\"version\":1,\"generated_at\":0,\"groups\":[]}")),
        ])
        let tokenCalls = FakeTransport.CallCount()
        let client = FeedClient(baseURL: baseURL, transport: transport, tokenProvider: {
            "token-\(tokenCalls.incrementAndGet())"
        })
        _ = try await client.fetch()
        XCTAssertEqual(tokenCalls.incrementAndGet(), 2)
    }

    func test401TwiceThrowsSignedOut() async {
        let transport = FakeTransport(steps: [
            .response(TransportResponse(statusCode: 401, data: Data(), contentType: nil)),
            .response(TransportResponse(statusCode: 401, data: Data(), contentType: nil)),
        ])
        let client = FeedClient(baseURL: baseURL, transport: transport, tokenProvider: { "token" })
        do {
            _ = try await client.fetch()
            XCTFail("expected signedOut")
        } catch {
            XCTAssertEqual(error as? FeedClientError, .signedOut)
        }
    }

    func test404ThrowsNotInstalledWithTheExactMessage() async {
        let transport = FakeTransport(steps: [.response(TransportResponse(statusCode: 404, data: Data(), contentType: nil))])
        let client = FeedClient(baseURL: baseURL, transport: transport, tokenProvider: { "token" })
        do {
            _ = try await client.fetch()
            XCTFail("expected notInstalled")
        } catch {
            XCTAssertEqual(error as? FeedClientError, .notInstalled)
            XCTAssertEqual((error as? FeedClientError)?.errorDescription, "The team feed is not installed on the server")
        }
    }

    func test5xxThrowsServerErrorWithAPlainSentence() async {
        let transport = FakeTransport(steps: [.response(TransportResponse(statusCode: 503, data: Data(), contentType: nil))])
        let client = FeedClient(baseURL: baseURL, transport: transport, tokenProvider: { "token" })
        do {
            _ = try await client.fetch()
            XCTFail("expected serverError")
        } catch {
            XCTAssertEqual(error as? FeedClientError, .serverError)
            XCTAssertFalse((error as? FeedClientError)?.errorDescription?.contains("serverError") ?? true)
        }
    }

    func testNetworkErrorFromTransportMapsToNetworkError() async {
        let transport = FakeTransport(steps: [.networkFailure])
        let client = FeedClient(baseURL: baseURL, transport: transport, tokenProvider: { "token" })
        do {
            _ = try await client.fetch()
            XCTFail("expected networkError")
        } catch {
            XCTAssertEqual(error as? FeedClientError, .networkError)
        }
    }

    func testVersionGreaterThanOneThrowsNeedsUpdateWithTheExactMessage() async {
        let transport = FakeTransport(steps: [.response(jsonResponse("{\"version\":2,\"generated_at\":0,\"groups\":[]}"))])
        let client = FeedClient(baseURL: baseURL, transport: transport, tokenProvider: { "token" })
        do {
            _ = try await client.fetch()
            XCTFail("expected needsUpdate")
        } catch {
            XCTAssertEqual(error as? FeedClientError, .needsUpdate)
            XCTAssertEqual((error as? FeedClientError)?.errorDescription, "This app needs an update to read the team feed")
        }
    }

    func testUndecodableBodyThrowsNeedsUpdate() async {
        let transport = FakeTransport(steps: [.response(jsonResponse("not even json"))])
        let client = FeedClient(baseURL: baseURL, transport: transport, tokenProvider: { "token" })
        do {
            _ = try await client.fetch()
            XCTFail("expected needsUpdate")
        } catch {
            XCTAssertEqual(error as? FeedClientError, .needsUpdate)
        }
    }

    func testHTMLBodyIsSignedOutNotADecodingError() async {
        let transport = FakeTransport(steps: [
            .response(TransportResponse(statusCode: 200, data: Data("<html><body>please sign in</body></html>".utf8), contentType: "text/html")),
        ])
        let client = FeedClient(baseURL: baseURL, transport: transport, tokenProvider: { "token" })
        do {
            _ = try await client.fetch()
            XCTFail("expected signedOut")
        } catch {
            XCTAssertEqual(error as? FeedClientError, .signedOut)
        }
    }

    // MARK: - Round-2 item 4: only a `SignedOutError`-conforming token failure means signed out

    func testTokenProviderThrowingAGenericErrorMapsToNetworkErrorNotSignedOut() async {
        // An outage (503/network error) while `refreshedAccessToken()` forces a refresh must NOT
        // read as "signed out" — only `SessionControllerError.notSignedIn` (which conforms to
        // `SignedOutError`) does. A plain `Error` here is exactly what that outage looks like
        // from `FeedClient`'s side.
        struct Boom: Error {}
        let transport = FakeTransport(steps: [.response(jsonResponse("{\"version\":1,\"generated_at\":0,\"groups\":[]}"))])
        let client = FeedClient(baseURL: baseURL, transport: transport, tokenProvider: { throw Boom() })
        do {
            _ = try await client.fetch()
            XCTFail("expected networkError")
        } catch {
            XCTAssertEqual(error as? FeedClientError, .networkError)
            XCTAssertFalse((error as? FeedClientError)?.isSignedOut ?? true)
        }
    }

    func testTokenProviderThrowingASignedOutErrorMapsToSignedOut() async {
        struct NotSignedIn: Error, SignedOutError {}
        let transport = FakeTransport(steps: [.response(jsonResponse("{\"version\":1,\"generated_at\":0,\"groups\":[]}"))])
        let client = FeedClient(baseURL: baseURL, transport: transport, tokenProvider: { throw NotSignedIn() })
        do {
            _ = try await client.fetch()
            XCTFail("expected signedOut")
        } catch {
            XCTAssertEqual(error as? FeedClientError, .signedOut)
            XCTAssertTrue((error as? FeedClientError)?.isSignedOut ?? false)
        }
    }

    func testRefreshedTokenProviderThrowingAGenericErrorMapsToNetworkErrorOnRetry() async {
        // Same as above but on the RETRY path (`refreshedTokenProvider`, after a first 401) —
        // the auth lane's `refreshedAccessToken()` is exactly what runs there.
        struct Boom: Error {}
        let transport = FakeTransport(steps: [
            .response(TransportResponse(statusCode: 401, data: Data(), contentType: nil)),
        ])
        let client = FeedClient(
            baseURL: baseURL, transport: transport,
            refreshedTokenProvider: { throw Boom() }, tokenProvider: { "token" }
        )
        do {
            _ = try await client.fetch()
            XCTFail("expected networkError")
        } catch {
            XCTAssertEqual(error as? FeedClientError, .networkError)
        }
    }

    func testFeedClientErrorIsSignedOutOnlyForSignedOutCase() {
        XCTAssertTrue(FeedClientError.signedOut.isSignedOut)
        for other: FeedClientError in [.notInstalled, .serverError, .networkError, .needsUpdate, .unexpectedStatus] {
            XCTAssertFalse(other.isSignedOut)
        }
    }

    // MARK: - FeedStaleness (signature pinned; brief: stale after 30s without a success)

    func testFeedStalenessConnectingBeforeFirstSuccess() {
        XCTAssertEqual(FeedStaleness.linkState(lastSuccessAt: nil, now: 1000), .connecting)
    }

    func testFeedStalenessLiveWithinWindow() {
        XCTAssertEqual(FeedStaleness.linkState(lastSuccessAt: 980, now: 1000), .live)
    }

    func testFeedStalenessStaleAfter30Seconds() {
        XCTAssertEqual(FeedStaleness.linkState(lastSuccessAt: 900, now: 1000), .stale(since: 900))
    }
}
