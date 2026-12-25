import Foundation

/// Pure decisions for permission/question cards: picks, can-send, key handling, answer building
/// (requests lane owns this file). Operates directly on `HuddleRequest.choices`/`question`/
/// `multiSelect` (round 2): the real gateway wire is one request = one question (or none at all
/// for `.permission`) with a single flat `choices` list
/// (`CanonicalPendingPrompt`, `/opt/hermes/tui_gateway/contracts/canonical_sessions.py:127-156`)
/// — there is no separate per-question sub-object.
public enum RequestRules {
    /// A `.question` request can be sent once it has a pick or free text — except an open-ended
    /// question (`choices` empty: free text is the only possible answer).
    public static func canSend(_ request: HuddleRequest, picks: Set<String>, otherAnswer: String) -> Bool {
        guard request.kind == .question else { return false }
        let trimmedOther = otherAnswer.trimmingCharacters(in: .whitespacesAndNewlines)
        if request.choices.isEmpty { return !trimmedOther.isEmpty }
        return !picks.isEmpty || !trimmedOther.isEmpty
    }

    /// Builds the `RequestAnswer` for a `.question` request. Multi-select joins every picked
    /// choice plus free text (if any) in pick order; single-select prefers free text when typed,
    /// else the one pick. Matches `clarify.respond`'s one-string answer
    /// (`/opt/hermes/tui_gateway/contracts/canonical.py:491-495`) — the JSON-array-string
    /// multi-select encoding is `AnswerFrames`'s job, not this file's.
    public static func buildAnswer(request: HuddleRequest, picks: Set<String>, otherAnswer: String) -> RequestAnswer {
        let trimmedOther = otherAnswer.trimmingCharacters(in: .whitespacesAndNewlines)
        if request.multiSelect {
            var ordered = request.choices.filter { picks.contains($0) }
            if !trimmedOther.isEmpty { ordered.append(trimmedOther) }
            return .multiChoice(ordered)
        }
        return .choice(trimmedOther.isEmpty ? (picks.first ?? "") : trimmedOther)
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

    /// Maps a "1".."9" key string to the choice index it picks (nil for anything else, or out
    /// of range for `choiceCount`).
    public static func choiceIndex(forKey key: String, choiceCount: Int) -> Int? {
        guard let n = Int(key), (1...9).contains(n), n <= choiceCount else { return nil }
        return n - 1
    }
}
