import Foundation

/// Pure decisions for permission/question cards: picks, can-send, key handling, answer building
/// (requests lane owns this file).
public enum RequestRules {
    /// A question request can be sent once every one of its questions has at least one pick
    /// (an option label, or free text typed into "Other answer…").
    public static func canSend(_ request: HuddleRequest, picks: [String: [String]]) -> Bool {
        guard request.kind == .question, !request.questions.isEmpty else { return false }
        return request.questions.allSatisfy { !(picks[$0.id]?.isEmpty ?? true) }
    }

    /// Builds the `RequestAnswer` to send for a question request from the current picks.
    public static func buildAnswer(picks: [String: [String]]) -> RequestAnswer {
        .answers(picks: picks)
    }

    /// Toggles one option: replaces the pick for single-select, adds/removes for multi-select.
    public static func togglePick(_ picks: [String: [String]], question: HuddleQuestion, optionLabel: String) -> [String: [String]] {
        var updated = picks
        var current = updated[question.id] ?? []
        if question.multiSelect {
            if let index = current.firstIndex(of: optionLabel) {
                current.remove(at: index)
            } else {
                current.append(optionLabel)
            }
        } else {
            current = current == [optionLabel] ? [] : [optionLabel]
        }
        updated[question.id] = current
        return updated
    }

    /// Maps a "1".."9" key string to the option index it picks (nil for anything else).
    public static func optionIndex(forKey key: String) -> Int? {
        guard let n = Int(key), (1...9).contains(n) else { return nil }
        return n - 1
    }
}
