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

    /// `$ command` plus the output tail, as separate lines for the Terminal panel.
    public static func terminalLines(_ snapshot: TerminalSnapshot) -> [String] {
        var lines = ["$ " + snapshot.command]
        if !snapshot.output.isEmpty { lines.append(snapshot.output) }
        return lines
    }
}
