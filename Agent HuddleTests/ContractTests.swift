#if canImport(HuddleCore)
import HuddleCore
#else
@testable import Agent_Huddle
#endif
import XCTest

final class ContractTests: XCTestCase {
    func testHuddleProgressDisplayString() {
        XCTAssertEqual(HuddleProgress(completed: 5, total: 7, label: "Animations", percent: nil).displayString, "5/7 Animations")
        XCTAssertEqual(HuddleProgress(completed: 2, total: 5, label: nil, percent: nil).displayString, "2/5")
        XCTAssertEqual(HuddleProgress(completed: nil, total: nil, label: nil, percent: 42).displayString, "42%")
        XCTAssertNil(HuddleProgress(completed: nil, total: nil, label: nil, percent: nil).displayString)
    }

    func testUnknownEnumStringsDecodeSafely() throws {
        let decoder = JSONDecoder()
        let role = try decoder.decode(AgentRole.self, from: Data("\"astronaut\"".utf8))
        XCTAssertEqual(role, .other)
        let state = try decoder.decode(AgentState.self, from: Data("\"orbiting\"".utf8))
        XCTAssertEqual(state, .idle)
        let kind = try decoder.decode(StepKind.self, from: Data("\"dance\"".utf8))
        XCTAssertEqual(kind, .other)
        let stepState = try decoder.decode(StepState.self, from: Data("\"paused\"".utf8))
        XCTAssertEqual(stepState, .pending)
        // Round 2 (PM review item D): an unrecognised request kind must decode as `.unknown`,
        // never `.question` (that would let the user "answer" something the gateway never asked).
        let reqKind = try decoder.decode(RequestKind.self, from: Data("\"mystery\"".utf8))
        XCTAssertEqual(reqKind, .unknown)
    }

    func testKnownEnumStringsRoundTrip() throws {
        let decoder = JSONDecoder()
        XCTAssertEqual(try decoder.decode(AgentState.self, from: Data("\"needs_permission\"".utf8)), .needsPermission)
        XCTAssertEqual(try decoder.decode(AgentState.self, from: Data("\"asks_question\"".utf8)), .asksQuestion)
        XCTAssertEqual(try decoder.decode(RequestKind.self, from: Data("\"permission\"".utf8)), .permission)
        XCTAssertEqual(try decoder.decode(RequestKind.self, from: Data("\"question\"".utf8)), .question)
        let encoder = JSONEncoder()
        let json = String(data: try encoder.encode(AgentState.needsPermission), encoding: .utf8)
        XCTAssertEqual(json, "\"needs_permission\"")
    }

    func testHuddleAgentSnakeCaseCodingKeys() throws {
        let agent = HuddleAgent(
            id: "a1", groupId: "g1", role: .developer, title: "Dev", statusLine: "Working",
            state: .working, progress: nil, steps: [], terminal: nil, slackUrl: "https://slack.example/x",
            requests: [], updatedAt: 1000
        )
        let data = try JSONEncoder().encode(agent)
        let json = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        XCTAssertEqual(json["group_id"] as? String, "g1")
        XCTAssertEqual(json["status_line"] as? String, "Working")
        XCTAssertEqual(json["slack_url"] as? String, "https://slack.example/x")
        XCTAssertEqual(json["updated_at"] as? Double, 1000)
        let decoded = try JSONDecoder().decode(HuddleAgent.self, from: data)
        XCTAssertEqual(decoded, agent)
    }

    /// Round 2 (item D): `HuddleRequest` gains `choices`/`question`/`multi_select`/`has_jobs`,
    /// matching `CanonicalPendingPrompt`
    /// (`/opt/hermes/tui_gateway/contracts/canonical_sessions.py:127-156`).
    func testHuddleRequestSnakeCaseCodingKeysAndRoundTrip() throws {
        let request = HuddleRequest(
            id: "prompt-1", agentId: "agent-1", kind: .question, summary: "Pick one", detail: nil,
            choices: ["A", "B"], question: "Pick one", multiSelect: true, hasJobs: false,
            sessionId: "session-1", executionGeneration: 2, createdAt: 100
        )
        let data = try JSONEncoder().encode(request)
        let json = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        XCTAssertEqual(json["agent_id"] as? String, "agent-1")
        XCTAssertEqual(json["multi_select"] as? Bool, true)
        XCTAssertEqual(json["has_jobs"] as? Bool, false)
        XCTAssertEqual(json["session_id"] as? String, "session-1")
        XCTAssertEqual(json["execution_generation"] as? Int, 2)
        XCTAssertEqual(json["created_at"] as? Double, 100)
        XCTAssertEqual(json["choices"] as? [String], ["A", "B"])
        let decoded = try JSONDecoder().decode(HuddleRequest.self, from: data)
        XCTAssertEqual(decoded, request)
    }

    func testRequestAnswerRoundTrips() throws {
        let answers: [RequestAnswer] = [.choice("once"), .choice("deny"), .choice(""), .multiChoice(["A", "B"]), .multiChoice([])]
        for answer in answers {
            let data = try JSONEncoder().encode(answer)
            let decoded = try JSONDecoder().decode(RequestAnswer.self, from: data)
            XCTAssertEqual(decoded, answer)
        }
    }

    func testLinkStateRoundTrips() throws {
        let states: [LinkState] = [.demo, .signedOut, .connecting, .live, .stale(since: 123), .failed(message: "network down")]
        for state in states {
            let data = try JSONEncoder().encode(state)
            let decoded = try JSONDecoder().decode(LinkState.self, from: data)
            XCTAssertEqual(decoded, state)
        }
    }

    func testStoredSessionRoundTripsAndExpiry() throws {
        let session = StoredSession(accessToken: "a", refreshToken: "r", expiresAt: 1000, provider: "nous", userId: "u1", loginId: "l1")
        let data = try JSONEncoder().encode(session)
        let json = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        XCTAssertEqual(json["access_token"] as? String, "a")
        XCTAssertEqual(json["user_id"] as? String, "u1")
        XCTAssertEqual(json["login_id"] as? String, "l1")
        let decoded = try JSONDecoder().decode(StoredSession.self, from: data)
        XCTAssertEqual(decoded, session)
        XCTAssertFalse(session.isExpired(now: 500))
        XCTAssertTrue(session.isExpired(now: 999))
    }

    /// Same JSON as the one full example in `docs/design/feed-contract.md` — keep both in sync.
    /// This is what the Python feed lane's output is expected to decode as.
    static let feedContractFixture = """
    {
      "version": 1,
      "generated_at": 1766668800.0,
      "groups": [
        {
          "id": "group-alpha",
          "title": "Cheat sheet \\u00b7 Tokens",
          "slack_url": "https://hooks.slack.example/archives/C0D017UCTS9/p1766668800",
          "agents": [
            {
              "id": "agent-pm-1",
              "group_id": "group-alpha",
              "role": "pm",
              "title": "Johnny5 (PM)",
              "status_line": "Writing the draft",
              "state": "working",
              "progress": {"completed": 3, "total": 5, "label": "Drafting", "percent": null},
              "steps": [
                {"id": "step-1", "kind": "read", "label": "Read video-spec.md", "state": "done"},
                {"id": "step-2", "kind": "edit", "label": "Write cheat-sheet.md", "state": "running"}
              ],
              "terminal": {"command": "npx hyperframes render . -o 03-huddle.mp4", "output": "rendering frame 84/139\\u2026"},
              "slack_url": "https://hooks.slack.example/archives/C0D017UCTS9/p1766668900",
              "requests": [],
              "updated_at": 1766668800.0
            },
            {
              "id": "agent-dev-1",
              "group_id": "group-alpha",
              "role": "developer",
              "title": "Dev 1",
              "status_line": "needs permission",
              "state": "needs_permission",
              "progress": null,
              "steps": [],
              "terminal": null,
              "slack_url": null,
              "requests": [
                {
                  "id": "prompt-123",
                  "agent_id": "agent-dev-1",
                  "kind": "permission",
                  "summary": "Bash: npx hyperframes render . -o out.mp4",
                  "detail": null,
                  "choices": ["once", "deny", "session", "always"],
                  "question": null,
                  "multi_select": false,
                  "has_jobs": false,
                  "session_id": "session-abc",
                  "execution_generation": 2,
                  "created_at": 1766668790.0
                }
              ],
              "updated_at": 1766668790.0
            }
          ]
        }
      ]
    }
    """

    func testFeedContractFixtureDecodes() throws {
        let data = Data(Self.feedContractFixture.utf8)
        let feed = try JSONDecoder().decode(HuddleFeed.self, from: data)
        XCTAssertEqual(feed.version, 1)
        XCTAssertEqual(feed.groups.count, 1)
        XCTAssertEqual(feed.groups[0].agents.first?.role, .pm)
        XCTAssertEqual(feed.groups[0].agents.last?.state, .needsPermission)
        let request = feed.groups[0].agents.last?.requests.first
        XCTAssertEqual(request?.kind, .permission)
        XCTAssertEqual(request?.choices, ["once", "deny", "session", "always"])
        XCTAssertNil(request?.question)
        XCTAssertEqual(request?.hasJobs, false)
        XCTAssertEqual(feed.groups[0].agents[0].progress?.displayString, "3/5 Drafting")
    }
}
