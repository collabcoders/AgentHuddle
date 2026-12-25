import Foundation

/// Pure text for the detail screen (detail lane owns this file).
public enum DetailText {
    /// Lower case, video-verbatim via `StatusText` (round-2 item E) — the same source `RowText`
    /// uses.
    public static func headerSubtitle(for agent: HuddleAgent) -> String {
        StatusText.subtitle(for: agent)
    }

    /// One plain line per step for the checklist (the real checklist UI picks its own icon from
    /// `step.state`/`step.kind`; this is just the text).
    public static func stepLine(_ step: HuddleStep) -> String {
        "[\(step.state.rawValue)] \(step.label)"
    }

    /// Windows a long checklist to at most `limit` rows instead of silently cutting it at the
    /// end: keeps the running step (and its surroundings) on screen rather than, say, a running
    /// step 9 of 12 scrolling off because the list only ever showed the first 8. Falls back to
    /// the last `limit` steps when nothing is running (matches "most recent" expectations when
    /// everything is done). Returns how many earlier steps were hidden so the view can show
    /// "N earlier" above the list; 0 when nothing was hidden.
    public static func visibleSteps(_ steps: [HuddleStep], limit: Int) -> (hiddenEarlier: Int, visible: [HuddleStep]) {
        guard limit > 0, steps.count > limit else { return (0, steps) }
        let start: Int
        if let runningIndex = steps.firstIndex(where: { $0.state == .running }) {
            let half = limit / 2
            start = min(max(0, runningIndex - half), steps.count - limit)
        } else {
            start = steps.count - limit
        }
        return (start, Array(steps[start..<(start + limit)]))
    }

    /// Text for the "N earlier" row shown above the checklist when `visibleSteps` hid some.
    public static func hiddenEarlierLabel(_ hiddenCount: Int) -> String {
        "\(hiddenCount) earlier"
    }

    /// `$ command` in lime monospace (Terminal panel, first line).
    public static func commandLine(_ snapshot: TerminalSnapshot) -> String {
        "$ " + snapshot.command
    }

    /// Up to `limit` output lines, always the LAST lines (a long-running command's most recent
    /// output, not its oldest). Empty output yields no lines (no empty box).
    public static func outputLines(_ snapshot: TerminalSnapshot, limit: Int = 5) -> [String] {
        guard !snapshot.output.isEmpty else { return [] }
        let lines = snapshot.output.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        return Array(lines.suffix(limit))
    }
}
