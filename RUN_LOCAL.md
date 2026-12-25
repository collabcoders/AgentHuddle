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

Open `https://github.com/collabcoders/AgentHuddle/settings/actions/runners/new` and copy the value after
`--token` in the "Configure" box (valid 1 hour). Then, with that value in place of `PASTE_TOKEN`
(the bare value: no `--token`, no `<>`):

```bash
bash /Users/jarguelles/Documents/AgentHuddle/Tools/install-ci-runner.sh PASTE_TOKEN
```

- It installs into `~/actions-runner-agenthuddle` as a per-user LaunchAgent. No admin.
- Pass the token: without an argument the script uses the GitHub token saved in the Keychain, and that one
  was refused (401) on 2026-12-03.
- Done when it prints `AgentHuddle CI runner installed as "…"`.
- Remove it later: `cd ~/actions-runner-agenthuddle && ./svc.sh stop && ./svc.sh uninstall`.

## 3. Run the app

Not available yet. Coming with the scaffold: `bash Tools/run-app.sh`, and F5 in VS Code.
