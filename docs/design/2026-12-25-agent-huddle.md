# Agent Huddle — design (PM-owned)

Johnny, 2026-12-25 (#brainstorming): "build me a native Mac OS app (Xcode/swift) named Agent Huddle
that will work exactly like this video demonstrates. I want to to manage, PMs, and all team members."
List layout answer: **A — grouped** (one row per project/PM, click to see its team).

Reference: `docs/reference/video-spec.md` (frame-by-frame read of his video) and
`docs/reference/sheet.jpg`. The app in the video is the open-source MIT project
`ahmeddwaheed/agent-huddle` (commit `00d7efb`); it reads Claude Code files on the same Mac.
Ours shows Johnny's Hermes dev team, which runs on his VPS.

## Decisions

- **D1 Name.** Product name `Agent Huddle` (byte-exact). Repo `collabcoders/AgentHuddle`, private,
  one branch `main`. Bundle id `com.collabcoders.AgentHuddle`. macOS 14+, Swift 5 language mode.
- **D2 Shape.** Menu-bar app with a small floating panel in the top-right corner, as in the video:
  it never takes keyboard focus from the app in front, opens by itself on the agent that needs him,
  ⌃⌥A opens or closes it. No Dock icon.
- **D3 Look = the video.** The UI is ported from the MIT source (views, robot faces, colours,
  lime accent, expanded request card). Its licence text and copyright line ship in
  `THIRD_PARTY_NOTICES.md`. Only the data layer is ours.
- **D4 Grouped list (his answer A).** Top level: one row per project that has activity, titled
  with the project name, showing the PM's current step and the group's progress. A badge shows the
  member count. Click a row: the team screen (PM first, then each developer / reviewer) with the
  same row design. Click a member: the detail screen from the video (step list + terminal tail).
  A group whose member needs Johnny shows that request on the top-level row, so nothing is hidden
  behind a click.
- **D5 Row content.** Robot face (one colour per visible row), title, current step, progress bar
  with `N/M label` or `NN%`. States: working, needs permission, asks a question, done, failed,
  idle. Done groups older than 1 hour collapse into one "done earlier" row.
- **D6 Requests.** "asks a question": header tag, question text, options (single, multiple, or
  his own text), `Send`. "needs permission": the command, `Allow`, `Deny` (optional note).
  The second button of each card opens the agent's Slack thread (the video's "In VS Code" /
  "Type in VS Code"); its label is `In Slack` / `Type in Slack` (written by the PM, Johnny may
  replace).
- **D7 Arrow and X.** Arrow opens the agent's Slack thread in Slack. X crosses the row off the
  list on this Mac only (it comes back if the agent starts working again); it never stops an agent.
- **D8 Link to the VPS.** The VPS accepts no incoming connections except its Hermes dashboard
  URL, which sits behind Johnny's Nous sign-in. The app signs in the way Hermes Desktop does
  (system browser, RFC 8252 / PKCE via `/auth/native/*`; the dashboard advertises `native_pkce`),
  keeps the tokens in the Keychain, and then reads a team feed over HTTPS with a Bearer token.
  The feed is a read-only dashboard plugin (`Server/huddle/`, mounted at `/api/plugins/huddle/`).
  Answers and Allow/Deny go back over the gateway's own prompt wire where it supports it.
  What is proven and what is not: `docs/design/link-probe.md`.
- **D9 Settings in the GUI.** The dashboard URL is typed once in the app's Settings and saved
  locally. Nothing about his instance is baked into the repo.
- **D10 Demo data.** A built-in sample team (`Demo` in Settings, and `HUDDLE_DEMO=1`) shows every
  screen and state without a connection, so the look can be judged before the link lands and CI
  can open the app.
- **D11 Sound + notification.** A sound when an agent needs him or finishes (header speaker
  toggles it). When the panel cannot show (full-screen app), a macOS notification instead.
- **D12 Nothing silent.** A lost connection, an expired sign-in or a feed error is a visible
  line in the panel with one button (`Sign in` / `Retry`). The list never goes quietly stale:
  rows show their age once the feed is older than 30 s.

## What the AI team does vs what stays deterministic

- Deterministic (code): everything in the app and the feed plugin. The feed is built from files
  the team already writes (delegation manifests and logs, harness runs, swarm boards, progress
  state, the registry). No model call is made to produce a row.
- AI: the agents being watched, nothing else.

## Not in v1

- Starting, stopping or steering agents from the app (read + answer only).
- Other instances than Johnny's own, Windows/Linux, App Store distribution.

## Repo shape (xcode-project-from-linux → new-mac-app-from-linux)

- `Agent Huddle/Core/**` Foundation-only Swift (models, feed decoding, grouping rules, auth/PKCE
  maths, formatting). Compiled by the app target and by `Tools/CorePackage` (`swift test` on Linux).
- `Agent Huddle/**` outside Core: SwiftUI/AppKit views and the menu-bar/panel shell.
- `Agent HuddleTests/**` one suite for both builds (dual import).
- `Server/huddle/dashboard/` the VPS feed plugin (`manifest.json`, `plugin_api.py`, tests).
- `Tools/gen_xcodeproj.py` generated project, `Tools/test.sh`, `Tools/run-app.sh`,
  `Tools/install-ci-runner.sh`, `.github/workflows/ci.yml` on Johnny's Mac runner.
