import Foundation

/// Pure rules for prompts read straight from the gateway (`App/Answer/PromptWatcher.swift`). The
/// feed plugin cannot see open prompts (`Server/huddle/README.md`), so the app attaches to the
/// feed's Slack sessions over `/api/ws` and lays what it finds over the feed here.
/// Lane `prompts` owns this file.
public enum PromptRules {
    /// The gateway sessions worth watching: every agent's `sessionId`, without duplicates.
    public static func sessionIds(in feed: HuddleFeed) -> Set<String> {
        Set(feed.groups.flatMap(\.agents).compactMap(\.sessionId))
    }

    /// `feed` with `prompts` (session id -> its open requests, oldest first) placed on the agent
    /// that carries that `sessionId`. An agent whose session has no entry in `prompts`, or an
    /// empty one, is returned unchanged ("an agent without prompts stays as it was") — the feed
    /// itself always starts a poll with `requests: []` (the plugin cannot see them,
    /// `Server/huddle/README.md`), so this never needs to clear a stale list, only ever lay a
    /// fresh one on top. Never duplicates: `requests` is REPLACED, never appended to, and this is
    /// a pure function of its two arguments, so calling it twice with the same inputs is a no-op.
    public static func merging(_ feed: HuddleFeed, prompts: [String: [HuddleRequest]]) -> HuddleFeed {
        guard !prompts.isEmpty else { return feed }
        let groups = feed.groups.map { group in
            HuddleGroup(id: group.id, title: group.title, slackUrl: group.slackUrl, agents: group.agents.map { agent in
                guard let sessionId = agent.sessionId, let sessionPrompts = prompts[sessionId], !sessionPrompts.isEmpty else {
                    return agent
                }
                let requests = sessionPrompts
                    .sorted { $0.createdAt < $1.createdAt }
                    .map { retagged(with: agent.id, $0) }
                // Same convention as `Core/Store/AnswerOutcome.swift`'s `AnsweredRequestFilter`
                // and `Core/Demo/DemoTeam.swift`: the OLDEST open request (index 0) decides the
                // row's state.
                let state: AgentState = requests[0].kind == .question ? .asksQuestion : .needsPermission
                return HuddleAgent(
                    id: agent.id, groupId: agent.groupId, role: agent.role, title: agent.title,
                    statusLine: agent.statusLine, state: state, progress: agent.progress, steps: agent.steps,
                    terminal: agent.terminal, slackUrl: agent.slackUrl, requests: requests,
                    updatedAt: max(agent.updatedAt, requests[0].createdAt), workingSince: agent.workingSince,
                    sessionId: agent.sessionId
                )
            })
        }
        return HuddleFeed(version: feed.version, generatedAt: feed.generatedAt, groups: groups)
    }

    /// `request` with `agentId` corrected to the row it was placed on — `PromptWatcher` builds
    /// every `HuddleRequest` before it knows which agent carries its session (it only knows
    /// session ids), so it stamps an empty `agentId` and `merging` fixes it up here, once, at the
    /// only point the feed and the prompt meet.
    private static func retagged(with agentId: String, _ request: HuddleRequest) -> HuddleRequest {
        HuddleRequest(
            id: request.id, agentId: agentId, kind: request.kind, summary: request.summary,
            detail: request.detail, choices: request.choices, question: request.question,
            multiSelect: request.multiSelect, hasJobs: request.hasJobs, sessionId: request.sessionId,
            executionGeneration: request.executionGeneration, createdAt: request.createdAt
        )
    }

    // MARK: - Wire prompt -> HuddleRequest (brief item 3)

    /// One raw prompt dict — exactly the shape `gateway/session_pending_controls.py::register`/
    /// `register_clarify` publish, whether read from `session.resume`'s own `prompts` array or
    /// from an `approval.request`/`clarify.request` event's `payload` — turned into the
    /// `HuddleRequest` the rest of the app already knows how to show and answer. `nil` for
    /// anything too malformed to show at all (no `prompt_id`). `agentId` is always `""`: the
    /// caller (`PromptWatcher`) only knows a session id at this point; `merging` fixes it up.
    /// `sessionId` is the id the app ASKED to watch (`HuddleAgent.sessionId`), never the id a
    /// compressed session's reply names instead — answering always needs to land on the row that
    /// asked. `receivedAt` is the wall-clock moment this prompt was read, used only when the wire
    /// itself carries no `created_at` (`gateway/session_pending_controls.py::_stamps`: that field
    /// is only stamped for a prompt with a deadline) — the best available ordering timestamp for
    /// deadline-less prompts, never invented beyond "now".
    public static func request(from payload: [String: Any], sessionId: String, receivedAt: Double) -> HuddleRequest? {
        guard let id = payload["prompt_id"] as? String, !id.isEmpty else { return nil }
        let choices = (payload["choices"] as? [String]) ?? []
        let executionGeneration = payload["execution_generation"] as? Int
        // `JSONSerialization` hands back `NSNumber` for a wire integer, which bridges to both
        // `Int` and `Double` — but a plain Swift `Int` literal (every fixture in `PromptTests`)
        // only bridges to `Double` via `NSNumber`, not a bare `as?` cast; read either shape so a
        // numeric `created_at` is never silently dropped in favour of `receivedAt`.
        let createdAt = asDouble(payload["created_at"]) ?? receivedAt
        // A prompt with `edit` (a schedule-edit card) carries only `once`/`deny`
        // (`session_pending_controls.py::register`: `if 'edit' in data: prompt['choices'] =
        // ['once', 'deny']`) but, like a `jobs` card, can't be judged from one command line —
        // `hasJobs` is the ONLY seam the rest of the app (`AllowDenyRules.canAllow`,
        // `RequestRules.showsAllowButton`) already uses to restrict a card to Deny/"In Slack", so
        // an `edit` prompt is folded into it rather than inventing a second, unused flag on the
        // frozen `HuddleRequest`.
        let hasJobs = payload["jobs"] != nil || payload["edit"] != nil
        switch payload["kind"] as? String {
        case "approval":
            return HuddleRequest(
                id: id, agentId: "", kind: .permission, summary: (payload["command"] as? String) ?? "",
                detail: approvalDetail(payload), choices: choices, question: nil, multiSelect: false,
                hasJobs: hasJobs, sessionId: sessionId, executionGeneration: executionGeneration, createdAt: createdAt
            )
        case "clarify":
            let question = payload["question"] as? String ?? ""
            return HuddleRequest(
                id: id, agentId: "", kind: .question, summary: question, detail: nil, choices: choices,
                question: question, multiSelect: (payload["multi_select"] as? Bool) ?? false, hasJobs: false,
                sessionId: sessionId, executionGeneration: executionGeneration, createdAt: createdAt
            )
        default:
            // A kind string this app doesn't recognise: never let it through as `.question` (that
            // would let Johnny send an answer the gateway never asked for) or `.permission`
            // (Allow/Deny tokens that may not even apply) — `.unknown`, "In Slack" only.
            return HuddleRequest(
                id: id, agentId: "", kind: .unknown, summary: (payload["command"] as? String)
                    ?? (payload["question"] as? String) ?? "", detail: nil, choices: choices,
                question: payload["question"] as? String, multiSelect: (payload["multi_select"] as? Bool) ?? false,
                hasJobs: hasJobs, sessionId: sessionId, executionGeneration: executionGeneration, createdAt: createdAt
            )
        }
    }

    /// `detail` text for an approval prompt: the tool `description` the gateway sent, plus `why`
    /// and `runs_on` appended as their own readable lines when present (brief item 3) — never
    /// just the raw field names, and nil (not `""`) when there is nothing at all to show.
    private static func approvalDetail(_ payload: [String: Any]) -> String? {
        var lines: [String] = []
        if let description = payload["description"] as? String, !description.isEmpty { lines.append(description) }
        if let why = payload["why"] as? String, !why.isEmpty { lines.append("Why: \(why)") }
        if let runsOn = payload["runs_on"] as? String, !runsOn.isEmpty { lines.append("Runs on: \(runsOn)") }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    /// One `session.resume` reply's worth of useful facts for `PromptWatcher`: the LIVE session id
    /// and `subscription_id` it must use for its own later `session.detach`
    /// (`gateway/session_controls.py:1042`: detach needs the exact subscription-map key the resume
    /// that created it was filed under, which is this reply's OWN `session_id` — possibly not the
    /// id that was asked, when the gateway resolved a compression continuation to its lineage
    /// root, `gateway/session_controls.py:924-945`) — plus the prompts already open at attach
    /// (`'prompts': list(snapshot.prompts)`, `session_controls.py:1024`), tagged with the id that
    /// was ASKED (`askedSessionId`), oldest first. `nil` for a reply missing either id: nothing
    /// useful to track without both.
    public static func resumeOutcome(result: [String: Any], askedSessionId: String, receivedAt: Double) -> ResumeOutcome? {
        guard let liveSessionId = result["session_id"] as? String, !liveSessionId.isEmpty,
              let subscriptionId = result["subscription_id"] as? String, !subscriptionId.isEmpty else { return nil }
        let rawPrompts = (result["prompts"] as? [[String: Any]]) ?? []
        let prompts = rawPrompts
            .compactMap { request(from: $0, sessionId: askedSessionId, receivedAt: receivedAt) }
            .sorted { $0.createdAt < $1.createdAt }
        var deadlines: [String: Double] = [:]
        for raw in rawPrompts {
            guard let id = raw["prompt_id"] as? String, let deadlineAt = deadline(from: raw) else { continue }
            deadlines[id] = deadlineAt
        }
        return ResumeOutcome(liveSessionId: liveSessionId, subscriptionId: subscriptionId, prompts: prompts, deadlines: deadlines)
    }

    public struct ResumeOutcome: Equatable {
        /// The gateway's own resolved session id for this attach — `PromptWatcher`'s key for the
        /// later `session.detach`, NEVER the id the rest of the app answers against.
        public let liveSessionId: String
        public let subscriptionId: String
        /// Already open when this connection attached, tagged with the ASKED session id.
        public let prompts: [HuddleRequest]
        /// `prompt_id` -> `deadline_at` for whichever of `prompts` carry one (brief item 12) —
        /// kept separately since `HuddleRequest` (frozen) has no field for it.
        public let deadlines: [String: Double]
    }

    /// `payload["deadline_at"]` (brief item 12) — present only for a prompt with a viewer timeout
    /// (`gateway/session_pending_controls.py::_stamps`: absent otherwise). `PromptWatcher` uses
    /// this to expire a card locally; `HuddleRequest` itself (frozen) carries no such field.
    public static func deadline(from payload: [String: Any]) -> Double? {
        asDouble(payload["deadline_at"])
    }

    /// `value as? Double` straight-up misses a plain Swift `Int` (only an `NSNumber` bridges to
    /// both) — real wire numbers decode via `JSONSerialization` as `NSNumber` either way, but a
    /// Swift `Int` literal (every numeric fixture in `PromptTests`) does not, so both are read.
    private static func asDouble(_ value: Any?) -> Double? {
        if let double = value as? Double { return double }
        if let int = value as? Int { return Double(int) }
        return nil
    }
}
