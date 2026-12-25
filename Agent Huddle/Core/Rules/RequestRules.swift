import Foundation

/// Pure decisions for permission/question cards: picks, can-send, key handling, answer building,
/// and which buttons/hints a card shows (requests lane owns this file). Operates directly on
/// `HuddleRequest.choices`/`question`/`multiSelect` (round 2): the real gateway wire is one
/// request = one question (or none at all for `.permission`) with a single flat `choices` list
/// (`CanonicalPendingPrompt`, `/opt/hermes/tui_gateway/contracts/canonical_sessions.py:127-156`)
/// — there is no separate per-question sub-object.
public enum RequestRules {
    /// A `.question` request can be sent once it has a pick that is still one of the prompt's own
    /// `choices` (a stale pick — the prompt's choices changed under it — never counts on its own)
    /// or free text. An open-ended question (`choices` empty) can only be answered with free
    /// text; whitespace-only text never counts as an answer.
    public static func canSend(_ request: HuddleRequest, picks: Set<String>, otherAnswer: String) -> Bool {
        guard request.kind == .question else { return false }
        let trimmedOther = otherAnswer.trimmingCharacters(in: .whitespacesAndNewlines)
        if request.choices.isEmpty { return !trimmedOther.isEmpty }
        let validPicks = picks.intersection(request.choices)
        return !validPicks.isEmpty || !trimmedOther.isEmpty
    }

    /// Builds the `RequestAnswer` for a `.question` request. Multi-select joins every still-valid
    /// picked choice plus free text (if any) in `choices` order (a stale pick is dropped);
    /// single-select prefers free text when typed, else the one pick that is still in `choices`
    /// (same stale-pick drop as `canSend`, taken in `choices` order since `picks` is unordered).
    /// Matches `clarify.respond`'s one-string answer
    /// (`/opt/hermes/tui_gateway/contracts/canonical.py:491-495`) — the JSON-array-string
    /// multi-select encoding is `AnswerFrames`'s job, not this file's.
    public static func buildAnswer(request: HuddleRequest, picks: Set<String>, otherAnswer: String) -> RequestAnswer {
        let trimmedOther = otherAnswer.trimmingCharacters(in: .whitespacesAndNewlines)
        if request.multiSelect {
            let ordered = request.choices.filter { picks.contains($0) }
            var result = ordered
            if !trimmedOther.isEmpty { result.append(trimmedOther) }
            return .multiChoice(result)
        }
        let validPick = request.choices.first { picks.contains($0) }
        return .choice(trimmedOther.isEmpty ? (validPick ?? "") : trimmedOther)
    }

    /// Toggles one choice: replaces the pick for single-select, adds/removes for multi-select.
    public static func togglePick(_ picks: Set<String>, multiSelect: Bool, choice: String) -> Set<String> {
        if multiSelect {
            var updated = picks
            if updated.contains(choice) { updated.remove(choice) } else { updated.insert(choice) }
            return updated
        }
        return picks == [choice] ? [] : [choice]
    }

    /// Maps a "1"..."9" key string to the choice index it picks (nil for anything else, or out
    /// of range for `choiceCount`).
    public static func choiceIndex(forKey key: String, choiceCount: Int) -> Int? {
        guard let n = Int(key), (1...9).contains(n), n <= choiceCount else { return nil }
        return n - 1
    }

    // MARK: - Permission card (board contract, queen 14:48:16 — binding)

    /// `Allow` only when the prompt is a permission, isn't a batched-jobs card (this app never
    /// builds the `include` answer that kind needs), and its own `choices` actually offer `once`.
    /// No "Always" button in v1 even when `choices` offers `session`/`always`.
    public static func showsAllowButton(_ request: HuddleRequest) -> Bool {
        request.kind == .permission && !request.hasJobs && request.choices.contains("once")
    }

    /// `Deny` only when the prompt's own `choices` actually offer `deny`. Independent of
    /// `hasJobs`: a batched-jobs card can still be denied outright, just never allowed here.
    public static func showsDenyButton(_ request: HuddleRequest) -> Bool {
        request.kind == .permission && request.choices.contains("deny")
    }

    /// The dim hint line a batched-jobs permission card shows instead of `Allow`; nil otherwise.
    public static func jobsHintText(_ request: HuddleRequest) -> String? {
        request.hasJobs ? "Pick the jobs in Slack" : nil
    }

    /// Key hints for a permission card: only the keys that actually do something on it.
    /// `allowBlocked` (PM review, follow-up): omit `↩ Allow` while
    /// `allowBlockedByUnseenCommand` blocks it — Return genuinely does nothing yet, and a key
    /// hint that implies otherwise would be misleading.
    public static func permissionKeyHints(_ request: HuddleRequest, queueCount: Int, allowBlocked: Bool) -> [String] {
        var hints: [String] = []
        if showsAllowButton(request), !allowBlocked { hints.append("↩ Allow") }
        if showsDenyButton(request) { hints.append("D Deny") }
        if queueCount > 1 { hints.append("← → Switch") }
        hints.append("Esc Close")
        return hints
    }

    /// Key hints for a question card: `1–N Pick` only when there are options to pick at all.
    public static func questionKeyHints(_ request: HuddleRequest, queueCount: Int) -> [String] {
        var hints: [String] = []
        if !request.choices.isEmpty { hints.append("1–\(min(request.choices.count, 9)) Pick") }
        hints.append("↩ Send")
        if queueCount > 1 { hints.append("← → Switch") }
        hints.append("Esc Close")
        return hints
    }

    /// Whether a command needs the collapse/expand controls: longer than the collapsed line
    /// count, by literal newlines or by wrapped-line length (ported heuristic from the MIT
    /// `CommandBlock`). He must be able to read ALL of a command before allowing it, so a
    /// truncated command always says so with `Show all` right there.
    public static func commandIsLong(_ text: String, collapsedLines: Int = 3, wrapThreshold: Int = 110) -> Bool {
        text.count > wrapThreshold || text.split(separator: "\n", omittingEmptySubsequences: false).count > collapsedLines
    }

    // MARK: - Allow safety: a long, still-collapsed command (PM review, follow-up)

    /// "a long command is cut after 3 lines while Allow is active and Return approves it, so he
    /// could approve a part he has not seen" — PM review. While a command is long (past
    /// `collapsedLines`, now 10 by default — `CommandBlock`'s own default, raised from 3) AND
    /// still collapsed, Allow must not fire: not the card's own button, and not the Return key
    /// that fires the same action in `HuddleStore` (wire-owned; this file only exposes the pure
    /// rule — the exact guard `HuddleStore.allow(_:)` needs is in the round-2 report/board
    /// contract, since this file cannot edit that one). Deny and "In Slack" are untouched: he
    /// never needs to have read the whole command to decline it or hand it to Slack.
    public static func allowBlockedByUnseenCommand(_ text: String, expanded: Bool, collapsedLines: Int = 10, wrapThreshold: Int = 110) -> Bool {
        !expanded && commandIsLong(text, collapsedLines: collapsedLines, wrapThreshold: wrapThreshold)
    }

    /// The short hint line a card shows while `allowBlockedByUnseenCommand` is true; nil
    /// otherwise (the Allow button's own disabled state is the only other signal then).
    public static func allowBlockedHintText(_ text: String, expanded: Bool, collapsedLines: Int = 10, wrapThreshold: Int = 110) -> String? {
        allowBlockedByUnseenCommand(text, expanded: expanded, collapsedLines: collapsedLines, wrapThreshold: wrapThreshold)
            ? "Show all to Allow" : nil
    }
}
