# Run Agent Huddle on your Mac

One command per block — paste each into Terminal in order. Assumes git + Xcode only (no Homebrew, no admin).
Repos live as siblings under `/Users/jarguelles/Documents`.

## 1. Get the repo

```bash
cd /Users/jarguelles/Documents && (git clone https://github.com/collabcoders/AgentHuddle.git 2>/dev/null || git -C AgentHuddle pull)
```

## 2. This repo's CI runner (installed 2026-12-25, nothing to do)

`MacBook-Pro-agenthuddle`, in `~/actions-runner-agenthuddle`, per-user LaunchAgent, no admin. It builds while the
Mac is awake. To install it again:

```bash
bash /Users/jarguelles/Documents/AgentHuddle/Tools/install-ci-runner.sh
```

- No argument needed: the GitHub token saved in the Keychain works (used for this install).
- Remove it later: `cd ~/actions-runner-agenthuddle && ./svc.sh stop && ./svc.sh uninstall`.

## 3. Run the app

```bash
cd /Users/jarguelles/Documents/AgentHuddle && git pull && bash Tools/run-app.sh
```

This builds `Agent Huddle.xcodeproj` and opens the app. It shows up as a small robot icon in
your menu bar (top-right of the screen) — click it to open the panel. There is no Dock icon on
purpose. The first run shows a built-in demo team (`HUDDLE_DEMO=1` also works as an environment
variable if you want to force it).

## 4. Try a specific demo screen

Pass one word to see that state instead of the normal team (quits any already-running copy
first). Each line opens the app with `HUDDLE_DEMO` set to that variant via `open --env`:

```bash
bash Tools/run-app.sh question
```

```bash
bash Tools/run-app.sh permission
```

```bash
bash Tools/run-app.sh queue
```

```bash
bash Tools/run-app.sh long
```

```bash
bash Tools/run-app.sh empty
```

Add --background after the variant (or on its own) to launch hidden instead of in front.

F5 in VS Code (or the default build task) runs the same script. Opening the folder in Xcode and
pressing ⌘R, or `swift run`, starts a different thing — a windowless Core-package build — so
always use `Tools/run-app.sh` (or the generated `Agent Huddle.xcodeproj`'s own scheme, run from
Xcode once it is open) to see the app itself.
