import Foundation

/// Deterministic demo data (D10) so every screen can be judged without a live VPS connection,
/// and so CI can open the app. Mirrors the MIT reference's `Demo.swift` variants (`HUDDLE_DEMO`):
/// `1` (default/unset), `permission`, `question`, `queue`, `long`, `empty`. Round 2 (item F.1):
/// the attention variants show the FULL four-row list (as the video does — frames 8/10 expand a
/// row inline, they never collapse the list to one group), with each member keeping its OWN
/// steps/terminal/progress rather than a copy of its PM's.
///
/// Round-2 defect 14 (PM review): a request's command must fit the agent asking it — the video
/// render request now attaches to `Polish · Watch Videos` (it didn't before: it sat on `Idea
/// Scout`'s developer, rendering a command that project never runs). Every group's PM also gets
/// its OWN steps/terminal matching its own row (the old code gave every PM the same generic
/// "render the hook" checklist regardless of which project its header progress/status line said
/// it was doing — group 1's PM showed "Reading the transcript" above a checklist about
/// rendering clips). Members have real-looking names (`Dev · Captions`, not `Dev 1`).
/// `workingSince` is set for every agent whose state is `.working`.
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
    /// `App/AppSettings.swift` decides whether demo mode is active otherwise — it defaults TRUE
    /// until a dashboard URL is saved, round-2 item A).
    public static var envVariant: String? {
        ProcessInfo.processInfo.environment["HUDDLE_DEMO"]
    }

    /// Builds the demo feed for one `HUDDLE_DEMO` variant. `variant` nil or `"1"` = the full
    /// base team (four video rows + failed + idle + two done-over-an-hour-ago).
    public static func feed(now: Double, variant: String?) -> HuddleFeed {
        let base = baseGroups(now: now)
        switch variant {
        case "empty":
            return HuddleFeed(version: 1, generatedAt: now, groups: [])
        case "permission":
            // Defect 14: the video-render command belongs to `Polish · Watch Videos` (index 0),
            // the group that is actually rendering.
            return HuddleFeed(version: 1, generatedAt: now, groups: attaching([permissionRequest(now: now)], toGroupAt: 0, in: base))
        case "question":
            return HuddleFeed(version: 1, generatedAt: now, groups: attaching([questionRequest(now: now)], toGroupAt: 1, in: base))
        case "queue":
            return HuddleFeed(version: 1, generatedAt: now, groups: attaching(queueRequests(now: now), toGroupAt: 2, in: base))
        case "long":
            return HuddleFeed(version: 1, generatedAt: now, groups: attaching([longRequest(now: now)], toGroupAt: 3, in: base))
        default:
            return HuddleFeed(version: 1, generatedAt: now, groups: base)
        }
    }

    // MARK: - Base team (variant "1" / unset / every attention variant's starting point)

    private static func baseGroups(now: Double) -> [HuddleGroup] {
        var groups = videoRows.enumerated().map { index, row in
            workingGroup(index: index, row: row, now: now)
        }
        groups.append(failedGroup(now: now))
        groups.append(idleGroup(now: now))
        groups.append(doneEarlierGroup(id: "demo-done-1", title: "Bump dependencies", now: now, hoursAgo: 2))
        groups.append(doneEarlierGroup(id: "demo-done-2", title: "Fix login redirect", now: now, hoursAgo: 3))
        return groups
    }

    private static func workingGroup(index: Int, row: VideoRow, now: Double) -> HuddleGroup {
        let id = "demo-video-\(index)"
        let pmProfile = pmProfiles[index % pmProfiles.count]
        let memberProfile = memberProfiles[index % memberProfiles.count]
        let pm = pmAgent(
            id: "\(id)-pm", groupId: id, title: row.title, statusLine: row.statusLine,
            completed: row.completed, total: row.total, label: row.label, now: now, profile: pmProfile
        )
        let dev = HuddleAgent(
            id: "\(id)-dev-1", groupId: id, role: .developer, title: memberProfile.title, statusLine: memberProfile.statusLine,
            state: .working, progress: memberProfile.progress, steps: memberProfile.steps, terminal: memberProfile.terminal,
            slackUrl: nil, requests: [], updatedAt: now, workingSince: now - memberProfile.workingForSeconds
        )
        return HuddleGroup(id: id, title: row.title, slackUrl: "https://slack.example/archives/\(id)", agents: [pm, dev])
    }

    private static func failedGroup(now: Double) -> HuddleGroup {
        let id = "demo-failed"
        let pm = pmAgent(
            id: "\(id)-pm", groupId: id, title: "Release notes", statusLine: "Build failed",
            completed: nil, total: nil, label: nil, now: now, profile: nil, state: .failed
        )
        return HuddleGroup(id: id, title: "Release notes", slackUrl: "https://slack.example/archives/\(id)", agents: [pm])
    }

    private static func idleGroup(now: Double) -> HuddleGroup {
        let id = "demo-idle"
        let pm = pmAgent(
            id: "\(id)-pm", groupId: id, title: "Docs cleanup", statusLine: "Idle",
            completed: nil, total: nil, label: nil, now: now, profile: nil, state: .idle
        )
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

    // MARK: - Attaching a request onto an existing base group's developer (F.1)

    /// Returns `groups` with `requests` attached to the developer (`agents[1]`) of
    /// `groups[groupIndex]`, its state/status line updated to match the first request's kind.
    /// The developer is no longer `.working` once it has an open request, so `workingSince`
    /// reverts to nil (the default) along with the state change.
    private static func attaching(_ requests: [HuddleRequest], toGroupAt groupIndex: Int, in groups: [HuddleGroup]) -> [HuddleGroup] {
        var groups = groups
        let group = groups[groupIndex]
        var agents = group.agents
        var dev = agents[1]
        let newState: AgentState = (requests.first?.kind == .question) ? .asksQuestion : .needsPermission
        dev = HuddleAgent(
            id: dev.id, groupId: dev.groupId, role: dev.role, title: dev.title,
            statusLine: newState == .asksQuestion ? "asks a question" : "needs permission",
            state: newState, progress: dev.progress, steps: dev.steps, terminal: dev.terminal,
            slackUrl: dev.slackUrl, requests: requests, updatedAt: requests.first?.createdAt ?? dev.updatedAt
        )
        agents[1] = dev
        groups[groupIndex] = HuddleGroup(id: group.id, title: group.title, slackUrl: group.slackUrl, agents: agents)
        return groups
    }

    // MARK: - Requests (shape matches `CanonicalPendingPrompt`, item D)

    /// Defect 14: the command fits the agent asking — `demo-video-0-dev-1` is `Polish · Watch
    /// Videos`'s own developer, and this IS the render command that project runs.
    private static func permissionRequest(now: Double) -> HuddleRequest {
        HuddleRequest(
            id: "demo-perm-1", agentId: "demo-video-0-dev-1", kind: .permission,
            summary: "Bash: npx hyperframes render . -o out.mp4", detail: nil,
            choices: ["once", "deny", "session", "always"], question: nil, multiSelect: false, hasJobs: false,
            sessionId: "demo-session-1", executionGeneration: 1, createdAt: now
        )
    }

    /// Fits `demo-video-1-dev-1` — `Breakdown reel`'s own developer, picking which clip opens it.
    private static func questionRequest(now: Double) -> HuddleRequest {
        HuddleRequest(
            id: "demo-question-1", agentId: "demo-video-1-dev-1", kind: .question,
            summary: "Which clip should open the breakdown?", detail: nil,
            choices: ["The failed deploy", "The flaky-test chase", "The 3am fix"],
            question: "Which clip should open the breakdown?", multiSelect: false, hasJobs: false,
            sessionId: "demo-session-2", executionGeneration: 1, createdAt: now
        )
    }

    /// Fits `demo-video-2-dev-1` — `Idea Scout`'s own developer, downloading/scoring candidates.
    private static func queueRequests(now: Double) -> [HuddleRequest] {
        let commands = ["yt-dlp -f best --batch-file ideas-batch-3.txt", "python score.py --batch 3 --in ideas/", "rm -rf ideas/.cache"]
        return commands.enumerated().map { index, command in
            HuddleRequest(
                id: "demo-queue-\(index)", agentId: "demo-video-2-dev-1", kind: .permission,
                summary: "Bash: \(command)", detail: nil, choices: ["once", "deny", "session", "always"],
                question: nil, multiSelect: false, hasJobs: false,
                sessionId: "demo-session-3", executionGeneration: 1, createdAt: now - Double(commands.count - index)
            )
        }
    }

    /// Fits `demo-video-3-dev-1` — `Cheat sheet · Tokens`'s own developer, publishing the doc.
    private static func longRequest(now: Double) -> HuddleRequest {
        let command = """
        cd /Users/demo/projects/cheat-sheet && npx markdownlint cheat-sheet.md --fix && git add -A && git commit -q -m "docs: finish the context-window and caching sections, with worked token-cost examples for each major provider" && git push origin HEAD:refs/heads/docs/cheat-sheet-tokens --force-with-lease
        """
        return HuddleRequest(
            id: "demo-long-1", agentId: "demo-video-3-dev-1", kind: .permission,
            summary: "Bash: \(command)", detail: "Commit and push the finished cheat sheet",
            choices: ["once", "deny"], question: nil, multiSelect: false, hasJobs: false,
            sessionId: "demo-session-4", executionGeneration: 1, createdAt: now
        )
    }

    // MARK: - Agent builders

    private static func pmAgent(
        id: String, groupId: String, title: String, statusLine: String,
        completed: Int?, total: Int?, label: String?, now: Double, profile: PmProfile?, state: AgentState = .working
    ) -> HuddleAgent {
        HuddleAgent(
            id: id, groupId: groupId, role: .pm, title: title, statusLine: statusLine, state: state,
            progress: (completed == nil && total == nil) ? nil : HuddleProgress(completed: completed, total: total, label: label, percent: nil),
            steps: profile?.steps ?? [], terminal: profile?.terminal, slackUrl: nil, requests: [], updatedAt: now,
            workingSince: state == .working ? now - (profile?.workingForSeconds ?? 1200) : nil
        )
    }

    /// One distinct PM profile per video row index (round-2 defect 14): the PM's own checklist
    /// and terminal line must agree with ITS row's header progress/status line — the old code
    /// gave every PM the identical "render the hook" checklist regardless of what its own row
    /// said it was doing (group 1's PM showed "Reading the transcript" above a render checklist).
    private struct PmProfile {
        let steps: [HuddleStep]
        let terminal: TerminalSnapshot
        let workingForSeconds: Double
    }

    private static let pmProfiles: [PmProfile] = [
        // 0: Polish · Watch Videos — "Rendering animations", 5/7 Animations.
        PmProfile(
            steps: [
                HuddleStep(id: "pm0-s1", kind: .read, label: "Read final-cut-transcript.md", state: .done),
                HuddleStep(id: "pm0-s2", kind: .edit, label: "Write style-sheet.md", state: .done),
                HuddleStep(id: "pm0-s3", kind: .terminal, label: "Render 01-hook.mp4", state: .running),
                HuddleStep(id: "pm0-s4", kind: .terminal, label: "Render 02-problem.mp4", state: .pending),
                HuddleStep(id: "pm0-s5", kind: .terminal, label: "Render 03-huddle.mp4", state: .pending),
            ],
            terminal: TerminalSnapshot(command: "npx hyperframes render . -o 03-huddle.mp4", output: "rendering frame 84/139…"),
            workingForSeconds: 1800
        ),
        // 1: Breakdown reel — "Reading the transcript", 2/5 Watching.
        PmProfile(
            steps: [
                HuddleStep(id: "pm1-s1", kind: .read, label: "Read clip-01.mp4 transcript", state: .done),
                HuddleStep(id: "pm1-s2", kind: .read, label: "Read clip-02.mp4 transcript", state: .running),
                HuddleStep(id: "pm1-s3", kind: .edit, label: "Write breakdown-outline.md", state: .pending),
                HuddleStep(id: "pm1-s4", kind: .other, label: "Pick the cold open", state: .pending),
            ],
            terminal: TerminalSnapshot(command: "wc -l clip-02-transcript.txt", output: "842 clip-02-transcript.txt"),
            workingForSeconds: 900
        ),
        // 2: Idea Scout — "Scoring 140 videos", 4/6 Scoring.
        PmProfile(
            steps: [
                HuddleStep(id: "pm2-s1", kind: .search, label: "Pull idea candidates", state: .done),
                HuddleStep(id: "pm2-s2", kind: .read, label: "Review the scoring rubric", state: .done),
                HuddleStep(id: "pm2-s3", kind: .agent, label: "Launch scoring batch 3", state: .running),
                HuddleStep(id: "pm2-s4", kind: .edit, label: "Compile leaderboard.md", state: .pending),
            ],
            terminal: TerminalSnapshot(command: "ls ideas/ | wc -l", output: "140"),
            workingForSeconds: 2100
        ),
        // 3: Cheat sheet · Tokens — "Writing the draft", 3/5 Drafting.
        PmProfile(
            steps: [
                HuddleStep(id: "pm3-s1", kind: .read, label: "Read token-pricing.md", state: .done),
                HuddleStep(id: "pm3-s2", kind: .edit, label: "Outline the section order", state: .done),
                HuddleStep(id: "pm3-s3", kind: .read, label: "Review draft section 2", state: .running),
                HuddleStep(id: "pm3-s4", kind: .other, label: "Merge in section 3", state: .pending),
            ],
            terminal: TerminalSnapshot(command: "git log -1 --stat cheat-sheet.md", output: "1 file changed, 42 insertions(+)"),
            workingForSeconds: 1500
        ),
    ]

    /// One distinct member profile per video row index — NOT a copy of the PM's steps/terminal/
    /// progress (round-2 item F.1), and a real-looking name, not `Dev 1` (defect 14).
    private struct MemberProfile {
        let title: String
        let statusLine: String
        let steps: [HuddleStep]
        let terminal: TerminalSnapshot
        let progress: HuddleProgress
        let workingForSeconds: Double
    }

    private static let memberProfiles: [MemberProfile] = [
        MemberProfile(
            title: "Dev · Render", statusLine: "Building the CapCut project",
            steps: [
                HuddleStep(id: "m0-s1", kind: .terminal, label: "Render 01-hook.mp4", state: .done),
                HuddleStep(id: "m0-s2", kind: .terminal, label: "Render 02-problem.mp4", state: .done),
                HuddleStep(id: "m0-s3", kind: .other, label: "Import clips into CapCut", state: .running),
                HuddleStep(id: "m0-s4", kind: .other, label: "Lay out the timeline", state: .pending),
            ],
            terminal: TerminalSnapshot(command: "capcut-cli import ./renders --project huddle.ccp", output: "imported 9/12 clips…"),
            progress: HuddleProgress(completed: 12, total: 20, label: "Renders", percent: nil),
            workingForSeconds: 720
        ),
        MemberProfile(
            title: "Dev · Captions", statusLine: "Watching clip 3 of 5",
            steps: [
                HuddleStep(id: "m1-s1", kind: .read, label: "Read clip-01.mp4 transcript", state: .done),
                HuddleStep(id: "m1-s2", kind: .read, label: "Read clip-02.mp4 transcript", state: .done),
                HuddleStep(id: "m1-s3", kind: .web, label: "Watch clip-03.mp4", state: .running),
                HuddleStep(id: "m1-s4", kind: .edit, label: "Write breakdown-notes.md", state: .pending),
            ],
            terminal: TerminalSnapshot(command: "ffplay clip-03.mp4 -vf \"select=eq(n\\,840)\"", output: "frame 840/2100…"),
            progress: HuddleProgress(completed: nil, total: nil, label: nil, percent: 45),
            workingForSeconds: 480
        ),
        MemberProfile(
            title: "Dev · Scoring", statusLine: "Scoring batch 2 of 3",
            steps: [
                HuddleStep(id: "m2-s1", kind: .search, label: "Pull batch 2 candidates", state: .done),
                HuddleStep(id: "m2-s2", kind: .agent, label: "Score batch 2 (LLM pass)", state: .running),
                HuddleStep(id: "m2-s3", kind: .edit, label: "Write scores.csv", state: .pending),
            ],
            terminal: TerminalSnapshot(command: "python score.py --batch 2 --in ideas/", output: "scored 80/140 ideas…"),
            progress: HuddleProgress(completed: 80, total: 140, label: "Scored", percent: nil),
            workingForSeconds: 1380
        ),
        MemberProfile(
            title: "Dev · Drafting", statusLine: "Writing section 2 of 4",
            steps: [
                HuddleStep(id: "m3-s1", kind: .read, label: "Read token-pricing.md", state: .done),
                HuddleStep(id: "m3-s2", kind: .edit, label: "Write section 1: Pricing", state: .done),
                HuddleStep(id: "m3-s3", kind: .edit, label: "Write section 2: Context windows", state: .running),
                HuddleStep(id: "m3-s4", kind: .edit, label: "Write section 3: Caching", state: .pending),
            ],
            terminal: TerminalSnapshot(command: "wc -w cheat-sheet.md", output: "612 cheat-sheet.md"),
            progress: HuddleProgress(completed: 2, total: 4, label: "Sections", percent: nil),
            workingForSeconds: 960
        ),
    ]
}
