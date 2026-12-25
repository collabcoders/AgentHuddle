import Foundation

/// Visible state of one request's answer in flight (round-2 item B.3): the card stays up and
/// keeps its picks on `.failed` so Johnny can retry; `respond` no longer swallows errors.
public enum AnswerOutcome: Equatable, Sendable {
    case sending
    case sent(label: String)
    case alreadyAnswered
    case failed(message: String)
}

/// The label shown on `.sent` (video frame 9: "Allowed ✓").
public enum AnswerResultText {
    public static func sentLabel(kind: RequestKind, answer: RequestAnswer) -> String {
        if kind == .question { return "Sent ✓" }
        if case .choice(let token) = answer, token == "deny" { return "Denied" }
        return "Allowed ✓"
    }
}

/// Round-2 defect 2 (binding board contract, queen 14:48:16): Allow/Deny must do nothing unless
/// the request's own shape actually supports it — the old `allow`/`deny` sent an answer
/// unconditionally. `HuddleStore` enforces this before ever calling `respond`; the requests
/// lane's card uses the same rule to decide which buttons to even show.
///
/// Wire item 8: this used to be its own copy of the requests lane's `RequestRules
/// .showsAllowButton`/`showsDenyButton` — two independent copies of the same decision — and
/// `canDeny`'s copy was missing the `kind == .permission` check `showsDenyButton` has, so the
/// `D` key could deny a QUESTION whose `choices` happened to include the literal string
/// `"deny"`. Delegating to `RequestRules` (requests lane owns those signatures, frozen) means
/// there is exactly one rule for both the keyboard and the card's buttons.
public enum AllowDenyRules {
    public static func canAllow(_ request: HuddleRequest) -> Bool {
        RequestRules.showsAllowButton(request)
    }

    public static func canDeny(_ request: HuddleRequest) -> Bool {
        RequestRules.showsDenyButton(request)
    }
}

/// Round-2 defect 4: an answered card must not come back. The next poll can still list a
/// request Johnny just answered (the gateway hasn't caught up yet) — without this, `FeedDiff`
/// would see it as brand new and re-fire `onNewRequest` (with sound) for something already
/// handled. `HuddleStore` remembers every id it has answered until the feed itself stops
/// listing it, filtering those requests out of every poll's feed before diffing.
public enum AnsweredRequestFilter {
    /// `feed` with every request whose id is in `answeredIds` removed from its agent, that
    /// agent's state folded back to `.working` (or to its next remaining request's kind).
    public static func removingAnswered(_ feed: HuddleFeed, answeredIds: Set<String>) -> HuddleFeed {
        guard !answeredIds.isEmpty else { return feed }
        return HuddleFeed(version: feed.version, generatedAt: feed.generatedAt, groups: feed.groups.map { group in
            HuddleGroup(id: group.id, title: group.title, slackUrl: group.slackUrl, agents: group.agents.map { agent in
                let remaining = agent.requests.filter { !answeredIds.contains($0.id) }
                guard remaining.count != agent.requests.count else { return agent }
                let newState: AgentState = remaining.isEmpty ? .working
                    : (remaining[0].kind == .question ? .asksQuestion : .needsPermission)
                return HuddleAgent(
                    id: agent.id, groupId: agent.groupId, role: agent.role, title: agent.title,
                    statusLine: agent.statusLine, state: newState, progress: agent.progress,
                    steps: agent.steps, terminal: agent.terminal, slackUrl: agent.slackUrl,
                    requests: remaining, updatedAt: agent.updatedAt, workingSince: agent.workingSince
                )
            })
        })
    }

    /// Ids worth continuing to remember: only those `feed` (the RAW, unfiltered poll result)
    /// still lists — once the gateway itself stops reporting an id, forget it, so the set never
    /// grows forever.
    public static func pruning(_ answeredIds: Set<String>, stillListedIn feed: HuddleFeed) -> Set<String> {
        guard !answeredIds.isEmpty else { return answeredIds }
        let present = Set(feed.groups.flatMap(\.agents).flatMap(\.requests).map(\.id))
        return answeredIds.intersection(present)
    }
}
