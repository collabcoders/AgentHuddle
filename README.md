# Agent Huddle

Agent Huddle is a lightweight macOS command center for managing your agentic software factory. Through its integration with Hermes, it brings multiple AI agents, roles, tasks, agent harnesses, and workflows together in one unified interface.

Monitor agent activity, track task progress, coordinate multi-agent workflows, respond to questions, and approve actions in real time. Stay connected to your agents through Slack or similar collaboration and communication platforms without constantly switching between applications.

Designed for agentic software development, Agent Huddle bridges the gap between autonomous execution and human oversight, providing a centralized workspace to manage, monitor, and orchestrate your AI-powered software factory.

<p align="center">
  <img src="docs/images/agent-live.png" width="344" alt="A PM agent at work: status line, progress bar and its latest steps">
  &nbsp;&nbsp;
  <img src="docs/images/question-live.png" width="357" alt="An agent asking which hook to use, with three answers to pick from">
</p>

<p align="center"><em>Left: a PM working on a real project. Right: an agent asking a question (demo team).</em></p>

## What it does

- **One row per project.** Each row shows the PM's status and progress. Click it to see the whole team, then an agent to see its steps.
- **Questions answered in place.** Pick an option or type your own answer.
- **Allow or deny commands.** You see the command first. A long one has to be opened in full before Allow works.
- **Tells you when it matters.** One sound and notification when an agent needs you, a different sound when one finishes.
- **Arrow** jumps to the agent's Slack thread. **X** crosses a row off; it comes back when that agent starts new work or needs you.

<p align="center">
  <img src="docs/images/list.png" width="340" alt="The project list with working, failed and idle rows">
  &nbsp;&nbsp;
  <img src="docs/images/permission.png" width="340" alt="An agent asking permission to run a command, with Allow and Deny buttons">
</p>

<p align="center"><em>The project list, and a permission request (demo team).</em></p>

## Floating window

Click the window icon next to the X to break the panel off the menu bar. It stays above your other apps, and you can drag it anywhere by its header.

Minimize it and only the agent's robot is left on screen. It jumps while the agent works, stands still when the agent is done, and shows a **?** when one needs you. Click it to open the window again.

Drag any edge or corner to resize it like any other window (300x180 minimum); once you do, your size is remembered everywhere the window opens, and the content scrolls instead of being cut off.

<p align="center">
  <img src="docs/images/robot-working.png" width="140" alt="The robot of a working agent">
  &nbsp;&nbsp;
  <img src="docs/images/robot-asks.png" width="140" alt="The robot with a question mark badge">
</p>

## Install

```bash
bash Tools/make-installer.sh
```

This builds a universal Release copy of the app and opens `Agent-Huddle-<version>.dmg`. Drag
**Agent Huddle** onto the **Applications** shortcut, then open it from there — not from the DMG
itself. The script quits a running copy first, so the new one can replace it.

There is no Dock icon: look for the robot in the menu bar, or press ⌃⌥A.

The app isn't notarized, so on another Mac the first open is blocked by Gatekeeper
("Agent Huddle" can't be opened because Apple cannot check it for malicious software). Open
**System Settings → Privacy & Security**, scroll to the message about Agent Huddle, and click
**Open Anyway**.

## Run it

You need macOS 14 or later and Xcode.

```bash
git clone https://github.com/collabcoders/AgentHuddle.git
```

```bash
cd AgentHuddle && bash Tools/run-app.sh
```

The panel opens at the top right of the screen with a built-in demo team, so you can try everything before connecting. There is no Dock icon: use the robot in the menu bar or ⌃⌥A.

To open the demo on a specific screen, add `question`, `permission`, `queue`, `long` or `empty`:

```bash
bash Tools/run-app.sh question
```

## Connect your own team

1. Install the feed on the machine that runs Hermes: copy `Server/huddle/dashboard/` to `plugins/huddle/dashboard/` in your Hermes home, and add `huddle` to `plugins.enabled` in the Hermes config. The feed's file paths are set at the top of `feed_core.py` and assume a Hermes home of `/opt/data`.
2. Set `dashboard.sessions: gateway` in the Hermes config and restart the dashboard. Without it the app can't see questions.
3. In the app, open Settings (the gear), paste your dashboard URL and click **Sign in**. Your browser opens the dashboard's own sign-in page.

The feed is read-only and never sends command text or command output. Your sign-in is kept in the Mac's Keychain.

Sign-in messages and what they mean are in [RUN_LOCAL.md](RUN_LOCAL.md).

## Keys

- **⌃⌥A**: open the panel, or minimize the floating window
- **1–3**: pick an answer
- **↩**: send the answer, or allow
- **D**: deny
- **← →**: move between waiting requests
- **Esc**: close the panel, or minimize the floating window

## Code

- `Agent Huddle/`: the app (Swift, SwiftUI and AppKit)
- `Server/huddle/`: the read-only Hermes dashboard plugin (Python)
- `Tools/`: run, test and project scripts
- `docs/design/`: design notes and the feed format

```bash
bash Tools/test.sh
```

```bash
bash Tools/test-server.sh
```

## Credits

The look is ported from [ahmeddwaheed/agent-huddle](https://github.com/ahmeddwaheed/agent-huddle) (MIT). Its license is in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
