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

This builds `Agent Huddle.xcodeproj` and opens the app. The panel opens by itself at the top right
of the screen. Click outside it to close it; the small robot icon in the menu bar or ⌃⌥A opens it
again. If macOS hides the icon (behind the notch, or a full menu bar), ⌃⌥A still works. There is
no Dock icon on purpose. The first run shows a built-in demo team (`HUDDLE_DEMO=1` also works as an environment
variable if you want to force it) — nothing is signed in yet, and nothing on your Mac (network,
Keychain, a notification permission prompt) is touched until you actually save a dashboard URL
in Settings (see "Sign in for real" below).

Click the window icon just before the X in the header to break the panel off into its own
floating window that stays above every other app and can be dragged anywhere by its header; click
the minus that replaces it there to shrink the window down to just the working agent's robot
(jumping while it works, still once it is done, with a small "?" badge if it needs you), and
clicking that robot expands the window again. Esc and ⌃⌥A minimize the window instead of closing
it. Only the X actually closes it — the icon has no X at all, just drag it or click it. Closing
puts the panel away entirely, but the app keeps running and the tray icon still opens it — next
launch reopens exactly whichever of the three (tray, window, icon) you left it in.

Drag any edge or corner of the floating window to resize it, exactly like any other app window —
down to 300x180, up to the size of your screen. The first drag switches the window to YOUR size:
it stops following the content's own height, the body scrolls instead, and that size (and
position, if you resized from the top or left) is remembered everywhere the window opens again —
minimize/expand, close and break off again, even after quitting and relaunching. A smaller screen
only clamps what is shown; your saved size comes back once you're on a bigger one again.

**Signing (r4 integration item 6):** the build above is unsigned
(`CODE_SIGNING_ALLOWED=NO`, same as CI). `run-app.sh` then code-signs the built app itself, so
macOS treats it as the SAME app across rebuilds instead of a brand-new one each time (which would
otherwise re-ask for Keychain access and may silently refuse the notification permission prompt):
- If you have an "Apple Development" signing identity installed (Xcode's own, from any Apple ID
  signed into Xcode), it signs with that — stable across every rebuild, so macOS only asks once.
- Otherwise it falls back to an ad hoc signature, printing "macOS may ask for Keychain access
  again after each build" — an ad hoc signature is derived from the binary's own contents, which
  change on every build, so macOS still sees a "new" app each time and may re-prompt.
- Either way, a signing failure never stops the run — it just continues unsigned and says so.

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

F5 in VS Code (or the default build task) runs the same script. In Xcode, open `Agent Huddle.xcodeproj` itself, pick
the "Agent Huddle" scheme and "My Mac", then press ⌘R: the panel opens the same way. (`swift run`
and opening `Tools/CorePackage` start a windowless package build, not the app.)

## 5. Sign in for real (connect to your own dashboard)

Everything above shows the demo team — nothing is signed in and nothing touches your network,
Keychain or a system notification prompt. To see your ACTUAL team feed:

1. Click the robot icon, then the gear icon (Settings).
2. Paste your dashboard's URL into DASHBOARD URL — e.g. `https://your-dashboard.example.com`
   (never a real one committed to this repo; `https` is required except for a local loopback
   address, which stays `http`) — and press Return, or go straight to step 3 (it saves the URL
   either way).
3. Click "Sign in". Your DEFAULT BROWSER opens to your dashboard's own native sign-in page (this
   app never talks to an identity provider directly — it's all PKCE against your dashboard).
4. Finish signing in there, the normal way for your dashboard. The browser then shows a small
   "you can close this window/tab now" page — Agent Huddle picked up the result over a local
   loopback connection the moment that page loaded, so you don't need to switch back manually.
5. Back in the app: the red/grey line under DASHBOARD URL disappears, the line below it reads
   "Connected" in green once the first real poll succeeds, and the button changes to "Sign out".
   Your real team feed replaces the demo one everywhere in the panel.
6. If something went wrong instead, the line under DASHBOARD URL turns red with one of these:

   | What it says | What it means |
   | --- | --- |
   | Enter a valid dashboard URL in Settings, then try again. | The URL itself wasn't accepted — empty, not a URL at all, or not `https://` (and not a loopback address). |
   | Couldn't open a local port for sign-in. Try again. | The app couldn't open the local listener it needs for the browser to call back into (another process may be using the port). |
   | That sign-in link didn't match this attempt. Try again. | The browser callback didn't match this attempt's own token — usually a stale browser tab left over from an earlier try. Click "Sign in" again. |
   | Sign-in didn't complete: *(reason)*. | Your dashboard's own sign-in provider reported an error; *(reason)* is whatever it said. |
   | Sign-in didn't complete. Try again. | The provider reported an error without a usable reason (or something tried to spoof one). |
   | Sign-in timed out. Try again. | Nothing came back within 5 minutes of the browser opening. |
   | No dashboard answered there. Check the address. | The address is mistyped, or the dashboard is restarting. The browser isn't opened. |
   | Couldn't reach the dashboard. Check your connection and try again. | A real network problem talking to the dashboard itself. |
   | The dashboard's sign-in provider is unreachable right now. | The dashboard answered, but it can't reach its OWN identity provider — try again shortly. |
   | Couldn't save your sign-in on this Mac. Try again. | Signing in worked, but saving the session to this Mac's Keychain failed (a full Keychain, a declined permission prompt, disk trouble). Click "Sign in" again. |

   "Not signed in" (grey, not red) is the normal state before your first sign-in, or right after
   "Sign out" — it's not an error.
7. Clicking "Cancel" while a sign-in is in progress stops that attempt and goes back to
   "Not signed in" — nothing partial is ever saved.
8. Saving a DIFFERENT dashboard URL while already signed in signs you out of the old one first
   (so its own "sign out" call reaches the right server), then connects fresh to the new one.

## 6. Build the installer DMG

```bash
cd /Users/jarguelles/Documents/AgentHuddle && git pull && bash Tools/make-installer.sh
```

Builds a universal (Apple Silicon + Intel) Release copy, signs it with your own Apple Development
identity when Xcode has one installed (ad hoc otherwise — see "Signing" in section 3; the same
rule applies here), quits a running copy, and opens `dist/Agent-Huddle-<version>.dmg`. Drag **Agent Huddle** onto
**Applications**, then run it from there. `--no-open` skips opening the DMG afterward;
`--adhoc` forces an ad hoc signature even when a real identity is installed (what CI uses, since
the runner must never touch your Keychain). Needs [uv](https://astral.sh/uv) for the DMG step
(`curl -LsSf https://astral.sh/uv/install.sh | sh`) — everything else is Xcode command-line tools
you already have.

