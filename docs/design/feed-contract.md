# Feed contract — what `huddle` returns, what the app decodes

This is the wire shape of `GET /api/plugins/huddle/feed` (and of `DemoTeam`'s in-process
`HuddleFeed`). It is defined once, in Swift, at `Agent Huddle/Core/Contract/*.swift`; this file
documents it for the Python feed lane and gives the one full worked example that a real Swift
test (`Agent HuddleTests/ContractTests.swift testFeedContractFixtureDecodes`) decodes verbatim.
Keep this file and that test's embedded fixture string in sync — if one changes, change both.

## Rules

- All keys are `snake_case`. All times are epoch seconds as a JSON number (`Double` in Swift).
- `version` is always `1` today; a future incompatible shape bumps it.
- Unknown enum strings (`role`, `state`, `kind` inside a step, a step's own `state`, a request's
  `kind`) must never fail decoding: the Swift side falls back to a safe case
  (`AgentRole.other`, `AgentState.idle`, `StepKind.other`, `StepState.pending`,
  `RequestKind.question`) rather than throwing. The Python side is free to send a kind/state it
  invented; old app versions degrade gracefully instead of losing the whole feed.
- `agents` within a group are ordered PM first, then developers/reviewers.
- A `HuddleRequest`'s `id` is the gateway's own `prompt_id` — reuse it verbatim so an answer can
  be sent back on the exact prompt the gateway is waiting on.

## Top-level shape

```
HuddleFeed
  version: Int            -- always 1
  generated_at: Double    -- epoch seconds this payload was built
  groups: [HuddleGroup]

HuddleGroup
  id: String
  title: String
  slack_url: String?      -- nil if there is no Slack thread yet
  agents: [HuddleAgent]   -- PM first

HuddleAgent
  id: String
  group_id: String
  role: "executive" | "pm" | "developer" | "reviewer" | "other"
  title: String
  status_line: String
  state: "working" | "needs_permission" | "asks_question" | "done" | "failed" | "idle"
  progress: HuddleProgress?
  steps: [HuddleStep]
  terminal: TerminalSnapshot?
  slack_url: String?
  requests: [HuddleRequest]   -- usually 0 or 1; more than 1 means a queue
  updated_at: Double

HuddleProgress
  completed: Int?
  total: Int?
  label: String?
  percent: Int?
  -- display rule (HuddleProgress.displayString): "N/M label" when completed+total are set,
  -- else "NN%" when percent is set, else indeterminate (no numbers).

HuddleStep
  id: String
  kind: "terminal" | "edit" | "read" | "search" | "web" | "agent" | "other"
  label: String
  state: "pending" | "running" | "done" | "failed"

TerminalSnapshot
  command: String
  output: String    -- capped and secret-redacted before it ever leaves the VPS

HuddleRequest
  id: String                    -- the gateway's prompt_id
  agent_id: String
  kind: "permission" | "question"
  summary: String                -- "Bash: <command>" for permission; the question text otherwise
  detail: String?
  questions: [HuddleQuestion]     -- populated for kind == "question"
  session_id: String?
  execution_generation: Int?
  created_at: Double

HuddleQuestion
  id: String
  header: String?                -- the video's "HOOK" tag; nil if none
  text: String
  options: [QuestionOption]
  multi_select: Bool

QuestionOption
  label: String
  detail: String?
```

## One full example

A single group (`Cheat sheet · Tokens`) with its PM mid-draft and a developer whose Bash command
needs permission:

```json
{
  "version": 1,
  "generated_at": 1766668800.0,
  "groups": [
    {
      "id": "group-alpha",
      "title": "Cheat sheet · Tokens",
      "slack_url": "https://hooks.slack.example/archives/C0D017UCTS9/p1766668800",
      "agents": [
        {
          "id": "agent-pm-1",
          "group_id": "group-alpha",
          "role": "pm",
          "title": "Johnny5 (PM)",
          "status_line": "Writing the draft",
          "state": "working",
          "progress": { "completed": 3, "total": 5, "label": "Drafting", "percent": null },
          "steps": [
            { "id": "step-1", "kind": "read", "label": "Read video-spec.md", "state": "done" },
            { "id": "step-2", "kind": "edit", "label": "Write cheat-sheet.md", "state": "running" }
          ],
          "terminal": {
            "command": "npx hyperframes render . -o 03-huddle.mp4",
            "output": "rendering frame 84/139…"
          },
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
              "questions": [],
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
```

This exact payload (same keys, same values) is embedded as a Swift string literal in
`Agent HuddleTests/ContractTests.swift` (`testFeedContractFixtureDecodes`) and decoded there as a
real test — that test is the enforcement that this document and the Swift contract never drift
apart.
