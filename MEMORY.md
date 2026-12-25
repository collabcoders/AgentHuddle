# Project Memory — Agent Huddle

> Durable per-project memory. Owned by this project's PM. Git-tracked. Read this + handoff.md before any work.
> Update when durable knowledge changes (decisions, architecture, conventions, gotchas) — NOT for task progress (that's handoff.md).
> Write facts and rules, one line each, with the why — patterns, not incident reports.

## Vision & core functionality (set by Executive — do not change without Executive approval)
- Johnny, 2026-12-25, verbatim: "can you build me a native Mac OS app (Xcode/swift) named Agent Huddle that will work exactly like this video demonstrates.  I want to to manage, PMs, and all team members.  Is this possible?"
- A small corner widget on his Mac that shows his Hermes dev team (the Executive, the PMs, their developers and reviewers, all running on the VPS): what each one is doing, which step, how far. When one needs him he answers a question or allows/denies in the widget, without opening Slack. Arrow jumps to the agent's Slack thread, X crosses it off.
- Reference video read frame by frame: `docs/reference/video-spec.md` + `docs/reference/sheet.jpg`. On-screen strings there are verbatim.
- Design with numbered decisions D1–D12: `docs/design/2026-12-25-agent-huddle.md`. Link findings: `docs/design/link-probe.md`.

## Decisions Johnny made
- 2026-12-25 — App name `Agent Huddle` (byte-exact), native macOS, Xcode/Swift.
- 2026-12-25 — List layout: he answered "A" = grouped: one row per project/PM, click to see its team (the other option was flat, every agent its own row).
- 2026-12-25 — "once the probe and plan is complete, please move to the new #agent-huddle channel to move to our standard process/workflow/harness": all building runs in the home channel through the harness (scaffold → lanes → verify → merge), not in the brainstorm thread.

## Architecture decisions
- 2026-12-25 — The look is ported from the MIT project `ahmeddwaheed/agent-huddle` @ `00d7efb` (it is the app in his video); only the data layer is ours. Why: "exactly like this video" is cheapest and most exact from the original views. Its licence + copyright line must ship in `THIRD_PARTY_NOTICES.md`. A copy of that source (no .git) is at `/opt/data/projects/agent-huddle-work/oss-ref`.
- 2026-12-25 — Link = the Hermes dashboard's public URL with Johnny's own sign-in (native PKCE, RFC 8252, tokens in the Keychain), reading a read-only dashboard plugin `huddle` (`Server/huddle/dashboard/`, mounted at `/api/plugins/huddle/`). Why: it is the only inbound door on the VPS and already gated; no new server, no new credential.
- 2026-12-25 — Answers and Allow/Deny go over the gateway's own prompt wire (`clarify.respond` / `approval.respond` on `/api/ws`); posting into the Slack thread is the fallback if a Slack-started session's prompt cannot be answered that way. Unproven until a lane exercises it.
- 2026-12-25 — Feed rows are built deterministically from files the team already writes; no model call produces a row.
- 2026-12-25 — Dashboard URL is a setting typed in the app's GUI and saved locally; nothing about his instance is committed.
- 2026-12-25 — Built-in demo team (`HUDDLE_DEMO=1` and a Settings toggle) so every screen is judgeable before the link lands and CI can open the app.

## Conventions
- Branch / push policy: one branch, `main`; standing push to `main`. No `dev` branch.
- Home channel: C0D017UCTS9 (#agent-huddle, private), since 2026-12-25. Started in #brainstorming (C0BRV7C41R9) thread 1798203876.507289, Hermes session 20261225_130437_40a83d11 (history stays there, searchable).
- Task source: Slack — full autonomy.
- Product copy: strings from the video are verbatim (`Agent Huddle`, `needs permission`, `asks a question`, `Allow`, `Deny`, `Send`, `Allowed ✓`, `Close`, `Terminal`). `In Slack` / `Type in Slack` were written by the PM and Johnny may replace them.
- Swift: language mode 5, macOS 14+, bundle id `com.collabcoders.AgentHuddle`, no Dock icon (menu-bar app).
- Repo shape and Linux/Mac build split follow skill `xcode-project-from-linux` → `references/new-mac-app-from-linux.md` (Core as a Swift package under `Tools/CorePackage`, generated project, `Tools/run-app.sh`, own Mac runner). Working example to copy conventions from: `/opt/data/projects/playlist/PlaylistDJTools`.
- CI runs on Johnny's Mac (`[self-hosted, macOS, johnny-mac]`), never on paid hosted macOS runners, and never through another repo's runner. Runner `MacBook-Pro-agenthuddle`, installed 2026-12-25; it runs only while the Mac is awake.
- No Fable/deep subagents or reviews unless Johnny asks in that request; lanes run on `standard`.

## Environment & how-to
- Run: `bash Tools/run-app.sh` (Mac, builds + opens `Agent Huddle.xcodeproj`'s app target).
  `.vscode/launch.json`/`tasks.json` run the same script. `HUDDLE_DEMO=1` (or no sign-in yet)
  shows the built-in demo team; `HUDDLE_DEMO=permission|question|queue|long|empty` picks a
  variant (`Core/Demo/DemoTeam.swift`). `HUDDLE_SNAPSHOT_DIR=<dir>` renders the judged screens
  offscreen to PNGs and exits; `HUDDLE_CI_HEADLESS=1` is the CI-only "stay alive, show nothing"
  mode (no status item, no popover) — never use it outside CI.
- Test (scaffold built 2026-12-25, verified green on this box):
  `bash Tools/test.sh` — Core package tests on Linux/Mac (`swift test --package-path
  Tools/CorePackage`), ends with `SUMMARY: <n> passed, <m> failed`; 17/17 at scaffold landing.
  `bash Tools/test-server.sh` — Python tests for `Server/huddle/dashboard` (auto-creates
  `Tools/.server-venv` with fastapi/httpx/pytest if the system python lacks them); 3/3 at
  scaffold landing. `bash Tools/test.sh`/`test-server.sh` + `python3 Tools/gen_xcodeproj.py &&
  git diff --exit-code -- '*.pbxproj'` are the Linux-side gates; `build` (xcodebuild) is
  `platform.build: darwin` in `.harness.json` and only runs for real in CI on Johnny's Mac.
- Linux Swift toolchain: `/opt/data/.local/swift/swift-6.0.3-RELEASE-debian12/usr/bin`,
  `LD_LIBRARY_PATH=/opt/data/.local/swift/shimlib`.
- Deploy: none (runs from Xcode / `Tools/run-app.sh` on his Mac).
- Verified commands (this box, 2026-12-25): `bash Tools/test.sh` (17 passed), `bash
  Tools/test-server.sh` (3 passed), `python3 Tools/gen_xcodeproj.py` (unchanged/written,
  self-checks clean), `python3 /opt/data/skills/.../pbxcheck.py` (0 dangling refs, 0 missing file
  refs), `harness doctor --save` (test PASS, server PASS, build FAIL as a committed
  `known_failure` — darwin-only, not runnable on this Linux box). Not yet verified: any real
  Xcode build/test/launch on a Mac (next: the first CI run on `MacBook-Pro-agenthuddle`).
- Repo layout: `Agent Huddle/Core/**` (Foundation-only, compiled by both the app target and
  `Tools/CorePackage`, module `HuddleCore`): `Contract/` (the feed's wire types —
  `docs/design/feed-contract.md` is the JSON doc), `Demo/DemoTeam.swift` (deterministic
  `HUDDLE_DEMO` feed), `Presentation/` (RowText/DetailText, list/detail lanes),
  `Rules/` (RequestRules/AttentionRules/GroupingRules, requests/shell/feed lanes), `Auth/` (PKCE
  maths, auth lane), `Feed/` (client+staleness, feed lane), `Answer/` (`/api/ws` frame building,
  answer lane). `Agent Huddle/App/**` + `Agent Huddle/UI/**`: SwiftUI/AppKit (`HuddleStore`,
  `AgentHuddleApp`/`AppDelegate`, `SnapshotRunner` are PM-owned; `App/Shell`, `App/Auth`,
  `App/Answer`, `UI/List`, `UI/Detail`, `UI/Requests`, `UI/Settings` are per-lane stubs;
  `UI/HuddleRoot.swift` + `UI/Components.swift` are shared/PM-owned, ported from the MIT source).
  `Agent HuddleTests/**`: one suite, dual import (`HuddleCore` on Linux / `@testable import
  Agent_Huddle` in Xcode). `Server/huddle/dashboard/`: the VPS feed plugin (stub feed today).
- Dashboard facts measured 2026-12-25: `/api/status` public, `auth_flows` = cookie + native_pkce, providers drain-secret + nous, version 1.1.0; every other path 401 without sign-in (real and bogus alike).
- Team data on the VPS the feed reads: `/opt/data/cache/delegation/live/<deleg>/manifest.json` + `task-N.log` (`PROGRESS: NN% — step` lines), `/opt/data/dev-team/harness/runs/`, swarm boards, `/opt/data/cache/progress`, `/opt/data/sessions/sessions.json`, `/opt/data/dev-team/registry.md` (channel → project).
- Dashboard plugins already on this box that overlap the feed: `founder-os` (`/roster`, `/stats`, `/feed`, `/conductor`, websocket `/events`; source `/opt/data/projects/founder-os`), `org-console` (`/org`), `harness` (`/runs`). The feed lane reads these FIRST and reuses or extends one where it fits (Johnny: extend the surface that exists before adding one); a new `huddle` plugin only for what none of them returns.

## Gotchas / lessons learned
- The dashboard gate answers 401 for every path, real or not: never read a 401 as "route exists". Test plugin routes by mounting the router in a bare FastAPI app under the same prefix.
- The gateway cannot be restarted from inside itself. If the new plugin needs a restart to mount, that is Johnny's click in the Nous portal.
- `approvals.unattended_mode` is `approve` on this box, so real "needs permission" cards will be rare; questions are the card he will see.
- Agent logs can contain tokens: the feed caps log tails and redacts secrets before returning them.
- `hermes config set plugins.enabled` replaces the whole list: read the current list and append.
- Another public app has the same name (the MIT one this look comes from). Ours has its own bundle id, so both can be installed side by side.

## People / integrations / external context
- Johnny's Mac: `/Users/jarguelles/Documents/AgentHuddle` (repos are siblings under Documents). Apple Silicon, macOS 27.2, Xcode 27.2.
- Work dir outside the repo: `/opt/data/projects/agent-huddle-work` (`reference/` = the video, frames, contact sheet; `oss-ref/` = the MIT source; `briefs/` = lane briefs and claims).
- Open items: (1) scaffold through the harness; (2) the three unproven link items in `docs/design/link-probe.md`.
