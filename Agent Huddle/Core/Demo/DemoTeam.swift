import Foundation

/// Deterministic demo data (D10) so every screen can be judged without a live VPS connection,
/// and so CI can open the app. Mirrors the MIT reference's `Demo.swift` variants (`HUDDLE_DEMO`):
/// `1` (default/unset), `permission`, `question`, `queue`, `long`, `empty`.
public enum DemoTeam {
    /// One row of the reference video's four groups (`docs/reference/video-spec.md`), verbatim.
    public struct VideoRow {
        public let title: String
        public let statusLine: String
        public let completed: Int
        public let total: Int
        public let label: String
    }

    /// Titles, status lines and progress copied verbatim from the reference video read.
    public static let videoRows: [VideoRow] = [
        VideoRow(title: "Polish · Watch Videos", statusLine: "Rendering animations", completed: 5, total: 7, label: "Animations"),
        VideoRow(title: "Breakdown reel", statusLine: "Reading the transcript", completed: 2, total: 5, label: "Watching"),
        VideoRow(title: "Idea Scout", statusLine: "Scoring 140 videos", completed: 4, total: 6, label: "Scoring"),
        VideoRow(title: "Cheat sheet · Tokens", statusLine: "Writing the draft", completed: 3, total: 5, label: "Drafting"),
    ]

    /// Reads `HUDDLE_DEMO` from the environment (nil when the app isn't in demo mode at all;
    /// callers treat nil the same as any other unset-variant value — the shell lane decides
    /// whether demo mode is active via a separate Settings toggle / nil check).
    public static var envVariant: String? {
        ProcessInfo.processInfo.environment["HUDDLE_DEMO"]
    }

    /// Builds the demo feed for one `HUDDLE_DEMO` variant. `variant` nil or `"1"` = the full
    /// base team (four video rows + failed + idle + two done-over-an-hour-ago).
    public static func feed(now: Double, variant: String?) -> HuddleFeed {
        switch variant {
        case "empty":
            return HuddleFeed(version: 1, generatedAt: now, groups: [])
        case "permission":
            return HuddleFeed(version: 1, generatedAt: now, groups: [permissionGroup(now: now)])
        case "question":
            return HuddleFeed(version: 1, generatedAt: now, groups: [questionGroup(now: now)])
        case "queue":
            return HuddleFeed(version: 1, generatedAt: now, groups: [queueGroup(now: now)])
        case "long":
            return HuddleFeed(version: 1, generatedAt: now, groups: [longCommandGroup(now: now)])
        default:
            return HuddleFeed(version: 1, generatedAt: now, groups: baseGroups(now: now))
        }
    }

    // MARK: - Base team (variant "1" / unset)

    private static func baseGroups(now: Double) -> [HuddleGroup] {
        var groups = videoRows.enumerated().map { index, row in
            workingGroup(id: "demo-video-\(index)", row: row, now: now)
        }
        groups.append(failedGroup(now: now))
        groups.append(idleGroup(now: now))
        groups.append(doneEarlierGroup(id: "demo-done-1", title: "Bump dependencies", now: now, hoursAgo: 2))
        groups.append(doneEarlierGroup(id: "demo-done-2", title: "Fix login redirect", now: now, hoursAgo: 3))
        return groups
    }

    private static func workingGroup(id: String, row: VideoRow, now: Double) -> HuddleGroup {
        let pm = pmAgent(id: "\(id)-pm", groupId: id, title: row.title, statusLine: row.statusLine,
                         completed: row.completed, total: row.total, label: row.label, now: now)
        let dev = memberAgent(id: "\(id)-dev-1", groupId: id, role: .developer, title: "Dev 1",
                               statusLine: "Implementing", state: .working,
                               progress: HuddleProgress(completed: row.completed, total: row.total, label: row.label, percent: nil), now: now)
        return HuddleGroup(id: id, title: row.title, slackUrl: "https://slack.example/archives/\(id)", agents: [pm, dev])
    }

    private static func failedGroup(now: Double) -> HuddleGroup {
        let id = "demo-failed"
        let pm = pmAgent(id: "\(id)-pm", groupId: id, title: "Release notes", statusLine: "Build failed",
                         completed: nil, total: nil, label: nil, now: now, state: .failed)
        return HuddleGroup(id: id, title: "Release notes", slackUrl: "https://slack.example/archives/\(id)", agents: [pm])
    }

    private static func idleGroup(now: Double) -> HuddleGroup {
        let id = "demo-idle"
        let pm = pmAgent(id: "\(id)-pm", groupId: id, title: "Docs cleanup", statusLine: "Idle",
                         completed: nil, total: nil, label: nil, now: now, state: .idle)
        return HuddleGroup(id: id, title: "Docs cleanup", slackUrl: nil, agents: [pm])
    }

    private static func doneEarlierGroup(id: String, title: String, now: Double, hoursAgo: Double) -> HuddleGroup {
        let updatedAt = now - hoursAgo * 3600
        let pm = HuddleAgent(
            id: "\(id)-pm", groupId: id, role: .pm, title: title, statusLine: "Done",
            state: .done, progress: HuddleProgress(completed: 1, total: 1, label: nil, percent: nil),
            steps: [], terminal: nil, slackUrl: "https://slack.example/archives/\(id)", requests: [], updatedAt: updatedAt
        )
        return HuddleGroup(id: id, title: title, slackUrl: "https://slack.example/archives/\(id)", agents: [pm])
    }

    // MARK: - Attention variants

    private static func permissionGroup(now: Double) -> HuddleGroup {
        let id = "demo-permission"
        let request = HuddleRequest(
            id: "demo-perm-1", agentId: "\(id)-dev-1", kind: .permission,
            summary: "Bash: npx hyperframes render . -o out.mp4", detail: nil, questions: [],
            sessionId: "demo-session-1", executionGeneration: 1, createdAt: now
        )
        let dev = memberAgent(id: "\(id)-dev-1", groupId: id, role: .developer, title: "Dev 1",
                               statusLine: "needs permission", state: .needsPermission, progress: nil, now: now, requests: [request])
        let pm = pmAgent(id: "\(id)-pm", groupId: id, title: "Idea Scout", statusLine: "Scoring 140 videos",
                         completed: 4, total: 6, label: "Scoring", now: now)
        return HuddleGroup(id: id, title: "Idea Scout", slackUrl: "https://slack.example/archives/\(id)", agents: [pm, dev])
    }

    private static func questionGroup(now: Double) -> HuddleGroup {
        let id = "demo-question"
        let question = HuddleQuestion(
            id: "demo-q-1", header: "HOOK", text: "Which hook should I use?",
            options: [
                QuestionOption(label: "The pain one", detail: nil),
                QuestionOption(label: "The number one", detail: nil),
                QuestionOption(label: "The question one", detail: nil),
            ],
            multiSelect: false
        )
        let request = HuddleRequest(
            id: "demo-question-1", agentId: "\(id)-dev-1", kind: .question,
            summary: question.text, detail: nil, questions: [question],
            sessionId: "demo-session-2", executionGeneration: 1, createdAt: now
        )
        let dev = memberAgent(id: "\(id)-dev-1", groupId: id, role: .developer, title: "Dev 1",
                               statusLine: "asks a question", state: .asksQuestion, progress: nil, now: now, requests: [request])
        let pm = pmAgent(id: "\(id)-pm", groupId: id, title: "Breakdown reel", statusLine: "Reading the transcript",
                         completed: 2, total: 5, label: "Watching", now: now)
        return HuddleGroup(id: id, title: "Breakdown reel", slackUrl: "https://slack.example/archives/\(id)", agents: [pm, dev])
    }

    private static func queueGroup(now: Double) -> HuddleGroup {
        let id = "demo-queue"
        let commands = ["docker compose up -d postgres", "npm run test:integration", "rm -rf .cache/jest"]
        let requests = commands.enumerated().map { index, command in
            HuddleRequest(
                id: "demo-queue-\(index)", agentId: "\(id)-dev-1", kind: .permission,
                summary: "Bash: \(command)", detail: nil, questions: [],
                sessionId: "demo-session-3", executionGeneration: 1, createdAt: now - Double(commands.count - index)
            )
        }
        let dev = memberAgent(id: "\(id)-dev-1", groupId: id, role: .developer, title: "Dev 1",
                               statusLine: "needs permission", state: .needsPermission, progress: nil, now: now, requests: requests)
        let pm = pmAgent(id: "\(id)-pm", groupId: id, title: "Polish · Watch Videos", statusLine: "Rendering animations",
                         completed: 5, total: 7, label: "Animations", now: now)
        return HuddleGroup(id: id, title: "Polish · Watch Videos", slackUrl: "https://slack.example/archives/\(id)", agents: [pm, dev])
    }

    private static func longCommandGroup(now: Double) -> HuddleGroup {
        let id = "demo-long"
        let command = """
        cd /Users/demo/projects/notes-app && rm -rf .vitest node_modules/.cache && git add -A && git commit -q -m "fix: quit works on the first try when a note has unsaved changes and the window is pinned on top" && git push origin HEAD:refs/heads/feature/very-long-branch-name-for-quit-dialog-fix --force-with-lease
        """
        let request = HuddleRequest(
            id: "demo-long-1", agentId: "\(id)-dev-1", kind: .permission,
            summary: "Bash: \(command)", detail: "Commit and push the quit fix", questions: [],
            sessionId: "demo-session-4", executionGeneration: 1, createdAt: now
        )
        let dev = memberAgent(id: "\(id)-dev-1", groupId: id, role: .developer, title: "Dev 1",
                               statusLine: "needs permission", state: .needsPermission, progress: nil, now: now, requests: [request])
        let pm = pmAgent(id: "\(id)-pm", groupId: id, title: "Cheat sheet · Tokens", statusLine: "Writing the draft",
                         completed: 3, total: 5, label: "Drafting", now: now)
        return HuddleGroup(id: id, title: "Cheat sheet · Tokens", slackUrl: "https://slack.example/archives/\(id)", agents: [pm, dev])
    }

    // MARK: - Agent builders

    private static func pmAgent(
        id: String, groupId: String, title: String, statusLine: String,
        completed: Int?, total: Int?, label: String?, now: Double, state: AgentState = .working
    ) -> HuddleAgent {
        HuddleAgent(
            id: id, groupId: groupId, role: .pm, title: title, statusLine: statusLine, state: state,
            progress: (completed == nil && total == nil) ? nil : HuddleProgress(completed: completed, total: total, label: label, percent: nil),
            steps: demoSteps(prefix: id), terminal: demoTerminal(), slackUrl: nil, requests: [], updatedAt: now
        )
    }

    private static func memberAgent(
        id: String, groupId: String, role: AgentRole, title: String, statusLine: String,
        state: AgentState, progress: HuddleProgress?, now: Double, requests: [HuddleRequest] = []
    ) -> HuddleAgent {
        HuddleAgent(
            id: id, groupId: groupId, role: role, title: title, statusLine: statusLine, state: state,
            progress: progress, steps: demoSteps(prefix: id), terminal: demoTerminal(), slackUrl: nil,
            requests: requests, updatedAt: now
        )
    }

    private static func demoSteps(prefix: String) -> [HuddleStep] {
        [
            HuddleStep(id: "\(prefix)-s1", kind: .read, label: "Read final-cut-transcript.md", state: .done),
            HuddleStep(id: "\(prefix)-s2", kind: .edit, label: "Write style-sheet.md", state: .done),
            HuddleStep(id: "\(prefix)-s3", kind: .terminal, label: "Render 01-hook.mp4", state: .running),
            HuddleStep(id: "\(prefix)-s4", kind: .terminal, label: "Render 02-problem.mp4", state: .pending),
            HuddleStep(id: "\(prefix)-s5", kind: .terminal, label: "Render 03-huddle.mp4", state: .pending),
            HuddleStep(id: "\(prefix)-s6", kind: .other, label: "Build CapCut project", state: .pending),
        ]
    }

    private static func demoTerminal() -> TerminalSnapshot {
        TerminalSnapshot(command: "npx hyperframes render . -o 03-huddle.mp4", output: "rendering frame 84/139…")
    }
}
