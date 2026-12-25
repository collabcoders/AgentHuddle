# Run Agent Huddle on your Mac

One command per block — paste each into Terminal in order. Assumes git + Xcode only (no Homebrew, no admin).
Repos live as siblings under `/Users/jarguelles/Documents`.

**State 2026-12-25: there is no app to run yet.** This file gets the run command when the scaffold lands.
The one step that is yours now is the CI runner, so the first Mac build can run.

## 1. Get the repo

```bash
cd /Users/jarguelles/Documents && (git clone https://github.com/collabcoders/AgentHuddle.git 2>/dev/null || git -C AgentHuddle pull)
```

## 2. Install this repo's CI runner (once)

```bash
cd /Users/jarguelles/Documents/AgentHuddle && git pull && bash Tools/install-ci-runner.sh
```

- It installs into `~/actions-runner-agenthuddle` as a per-user LaunchAgent. No admin.
- It uses the GitHub token saved in your Keychain by an earlier runner install. If it stops at a hidden
  `Token:` prompt, that token was never saved on this Mac: create one at
  `https://github.com/settings/tokens/new?scopes=repo&description=Mac%20CI%20runners`
  (classic, **repo** scope, **No expiration**), paste it at the prompt (never into Slack). It is
  saved and not asked for again.
- Done when it prints `AgentHuddle CI runner installed as "…"`.
- Remove it later: `cd ~/actions-runner-agenthuddle && ./svc.sh stop && ./svc.sh uninstall`.

## 3. Run the app

Not available yet. Coming with the scaffold: `bash Tools/run-app.sh`, and F5 in VS Code.
