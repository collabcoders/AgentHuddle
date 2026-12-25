# Run Agent Huddle on your Mac

One command per block — paste each into Terminal in order. Assumes git + Xcode only (no Homebrew, no admin).
Repos live as siblings under `/Users/jarguelles/Documents`.

**State 2026-12-25: there is no app to run yet.** This file gets the run command when the scaffold lands.
The CI runner is installed, so Mac builds can run.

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

Not available yet. Coming with the scaffold: `bash Tools/run-app.sh`, and F5 in VS Code.
