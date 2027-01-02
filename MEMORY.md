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
- 2027-01-02 — Installer is for Johnny's own Macs only (he answered "A"): no Developer ID certificate, no notarization, no public release. Revisit only if other people need to install it.

## Architecture decisions
- 2026-12-25 — The look is ported from the MIT project `ahmeddwaheed/agent-huddle` @ `00d7efb` (it is the app in his video); only the data layer is ours. Why: "exactly like this video" is cheapest and most exact from the original views. Its licence + copyright line must ship in `THIRD_PARTY_NOTICES.md`. A copy of that source (no .git) is at `/opt/data/projects/agent-huddle-work/oss-ref`.
- 2026-12-25 — Link = the Hermes dashboard's public URL with Johnny's own sign-in (native PKCE, RFC 8252, tokens in the Keychain), reading a read-only dashboard plugin `huddle` (`Server/huddle/dashboard/`, mounted at `/api/plugins/huddle/`). Why: it is the only inbound door on the VPS and already gated; no new server, no new credential.
- 2026-12-25 — Answers and Allow/Deny go over the gateway's own prompt wire (`clarify.respond` / `approval.respond` on `/api/ws`); posting into the Slack thread is the fallback if a Slack-started session's prompt cannot be answered that way. Unproven until a lane exercises it.
- 2026-12-25 — Open prompts come from the gateway, not the feed plugin (separate process, cannot see them): the app attaches with `session.resume {omit_messages: true}` to the Slack sessions the feed names (`HuddleAgent.sessionId`) and reads `prompts` plus the live events. Slack sessions only: the owner check and the "is a viewer attached" side effects in `/opt/hermes/gateway` apply to LOCAL sessions. Read from source, not yet exercised.
- 2026-12-26 — The feed never copies any character of a command or its output: constant labels from `_LABEL_TABLE` and numbers only. Why: masking (3 rounds) and allowlisting (1 round) each leaked in the PM's fake-secret tests (`agent-huddle-work/briefs/attack*.py`). Titles and progress lines are agent-written sentences and still pass only through `redact()`.
- 2026-12-26 — The VPS needs `dashboard.sessions: gateway` (Johnny's choice). On Hermes Cloud the default is `legacy`: `/api/ws` then opens the dashboard process's own copy of a Slack session, whose `session.resume` reply has no `subscription_id` or `prompts`, so the app says "Can't read requests" and never sees a question. Check: `/api/status` has `session_relay.state: ready`. Read at dashboard start: `/command/s6-svc -r /run/service/dashboard` (Slack keeps running).
- 2026-12-26 — Questions wait 10 minutes (`agent.clarify_timeout: 600` on the VPS, all projects; Johnny's choice). The default 90 s expired before he could reach the app.
- 2026-12-26 — Installing the feed: copy `Server/huddle/dashboard/` from `main` to `/opt/data/plugins/huddle/dashboard/`; Hermes mounts it on the first signed-in request. `hermes plugins enable` does not know dashboard-only plugins; use `hermes config set plugins.enabled '[…]'` with the full list.
- 2026-12-26 — `approvals.unattended_mode: approve` on the VPS auto-approves commands, so Allow/Deny cards are rare in live use; questions are the normal case.
- 2026-12-25 — Feed rows are built deterministically from files the team already writes; no model call produces a row.
- 2026-12-25 — Dashboard URL is a setting typed in the app's GUI and saved locally; nothing about his instance is committed.
- 2026-12-25 — Built-in demo team (`HUDDLE_DEMO=1` and a Settings toggle) so every screen is judgeable before the link lands and CI can open the app.
- 2026-12-25 (round 2) — `HuddleRequest`'s answer contract (`choices`/`question`/`multiSelect`/`hasJobs`, `RequestAnswer.choice`/`.multiChoice`, the `approval.respond`/`clarify.respond` frames) matches the real gateway verbatim, grepped read-only from `/opt/hermes` (never import/call the running gateway): `tui_gateway/contracts/canonical.py` (`ClarifyRespondParams`, `PromptResponseResult`), `canonical_sessions.py` (`CanonicalApprovalParams`, `CanonicalPendingPrompt`), `gateway/session_pending_controls.py` (choices construction, the respond dispatcher), `approval/clarify_gateway.py` (multi-select JSON-array-string encoding). Citations with file:line live in `docs/design/feed-contract.md`/`answer-path.md`. The round-1 contract had invented `allow`/`note`/`answers` fields the gateway would have refused.
- 2026-12-25 (round 2) — `AppSettings` (`UserDefaults`, injectable suite) makes `demoMode` default TRUE until a dashboard URL is saved, so a normal `Tools/run-app.sh` launch shows the demo team instead of an empty signed-out panel; `HUDDLE_DEMO` still wins when set. CI/snapshots always construct `AppSettings` on a throwaway suite (`AppSettings.throwawaySuite()`), never `.standard` — Johnny's real defaults are never touched by a build or a snapshot render.
- 2026-12-25 (round 2, core's 17-defect fix) — `AppSettings.demoMode` is legacy/inert: `SessionController.signOut()` still writes it (harmless), but nothing reads it for the demo decision any more, because that write is an automatic side effect, not a deliberate choice, and was silently flipping a signed-out app with a saved dashboard URL back into showing the demo team. The real decision (`HuddleStore.resetFeedForCurrentConnection`) is `HUDDLE_DEMO` env first, then `dashboardURL.isEmpty || AppSettings.showDemoOverride`. `HuddleStore.demoMode` (get/set) is the new seam onto `showDemoOverride` — a deliberate, user-facing "Show demo team" switch that DOES override a saved URL in both directions (unlike the sign-out side effect). Any lane adding a demo toggle to Settings binds to `store.demoMode`, never constructs its own `AppSettings()`.
- 2026-12-27 — Floating window (`docs/design/floating-window.md`): one panel, one place at a
  time — `PanelMode` (`closed`/`window`/`icon`) and all placement/decision math (clamp, minimize/
  expand, height change, hot-key/tray-click/Esc/launch) are pure Foundation in
  `Core/Rules/PanelPlacement.swift`, Linux-tested; `MascotRules.swift` decides which robot the
  minimized icon shows. `App/Shell/FloatingPanel.swift`: `FloatingPanelController` owns both
  `NSPanel`s + `mode` (every AppKit effect behind a settable closure, so tests never show a real
  window); it alone sets frames — panels use a plain `HuddleHostingView` (`NSHostingView`
  subclass) as `contentView`, never `NSHostingController`/`preferredContentSize`, so AppKit never
  resizes either one behind it. `MascotIcon.contentSize` is the ONE real-content-size constant
  for the icon (panel size + placement math + its own `.frame` all use it — the robot itself
  stays 44pt). Rounded corners + the window's own drop shadow come from `NSVisualEffectView`'s
  PUBLIC `maskImage` (stretchable, cap insets = radius) — never any private `NSWindow` property.

- 2027-01-02 — Installer (`docs design` n/a, brief `agent-huddle-work/briefs/installer-full.md`):
  `Tools/make-installer.sh` (macOS only) builds a universal Release `.app`
  (`ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO`, `-destination 'generic/platform=macOS'`), signs it
  (`--options runtime`, Apple Development identity or ad hoc — `--adhoc` skips the Keychain lookup
  entirely, which is why CI always passes it on a public repo's runner), checks both archs +
  `codesign --verify --deep --strict` + the version + the icon before packing, and builds
  `dist/Agent-Huddle-<version>.dmg` with `dmgbuild` (pinned `1.6.7`, run through `uv run
  --no-project --with dmgbuild==1.6.7` so no system Python install is needed) from
  `Tools/installer/dmg_settings.py`. dmgbuild writes the window's `.DS_Store` and volume icon
  directly (no AppleScript/Finder scripting — that raises a permission prompt on the runner, which
  IS Johnny's own Mac). The DMG window background (`Tools/installer/background.png` + `@2x`,
  drawn by `make_background.py`, combined into one retina TIFF with `tiffutil -cathidpicheck` at
  build time) is a flat mid-light grey (`#8C8C90`) with one plain arrow and no text, chosen
  because Finder draws a disk image's own item labels black in light mode and white in dark mode,
  and the image itself never changes with that — a near-white or near-black background would only
  keep one of the two readable.
- 2027-01-02 — Window height: `HuddleRoot` reports its own height with `onGeometryChange`, never a
  `PreferenceKey` (that report never reached the controller, so the window kept the popover's height
  and long screens were cut off). The hosted root needs `.frame(minHeight: 0, maxHeight: .infinity,
  alignment: .top)`: without `minHeight: 0` the overflow is centred and the header is cut too.
  `FloatingPanelControllerTests` covers both with real layout; the panel snapshots do not, because
  they render `HuddleRoot` without the panel.
- 2027-01-02 — Window resizing (`docs/design/floating-window.md`'s "Resizing" section): the window
  panel's style mask gains `.resizable` (native edge/corner resize, no hand-made handles); the icon
  panel never does — it stays fixed. `FloatingPanelController` is the window panel's
  `NSWindowDelegate`: `windowWillStartLiveResize` is the ONLY thing that ever sets
  `store.windowUserSized = true` (a plain `setFrame` — break-off, minimize/expand, a screen-change
  reclamp — never counts), and `windowDidEndLiveResize` saves `AppSettings.windowSize` (validated
  against `PanelPlacement.minimumWindowSize`, 300x180 — every header already fits there, verified by
  construction via `DetailHeader`'s own `ViewThatFits` fallback, not by widening the floor) and the
  top-left corner (a resize from the top or left moves it). `HuddleRoot` reads `store.windowUserSized`
  (gated on `surface == .window`, so the popover is never affected by it) to switch from the
  fit-to-content look (340pt wide, body capped at 520pt) to filling the window at full width/height;
  `contentHeightChanged` is a no-op forever once user-sized. `NSPanel.maxSize` is kept at the current
  screen's `visibleFrame` size (re-set on every present + screen-change) so a live drag can never grow
  the window past its screen; `PanelPlacement.clamp` (already existed) is what shrinks an oversized
  SAVED size to fit a smaller screen without ever overwriting the saved value itself.
- 2027-01-02 — `FloatingPanelController` had to become an `NSObject` subclass (it was a plain Swift
  class) to conform to `NSWindowDelegate` — an `@objc` protocol needs `NSObjectProtocol`. `AppDelegate`
  already does the same thing for `NSPopoverDelegate`; the same `@MainActor` class conforming to a
  plain AppKit delegate protocol compiles fine in this project's Swift 5 language mode (proven by
  that existing conformance, not a new risk this lane introduced).
- 2027-01-02 — Real Mac CI gotcha: manually posting `NSWindow.willStartLiveResizeNotification`
  through the default `NotificationCenter` DOES reach a window's delegate (`windowWillStartLiveResize`
  fires), but posting `NSWindow.didEndLiveResizeNotification` the same way does NOT reliably reach
  `windowDidEndLiveResize` — found by 7 real test failures on the first Mac CI round for this lane
  (`settings.windowSize` stayed nil after a simulated resize), even though both notifications are
  documented identically. `FloatingPanelControllerTests` calls the delegate methods directly
  (`controller.windowWillStartLiveResize(Notification(...))` / `windowDidEndLiveResize(...)`) to
  simulate a live resize instead — exactly what AppKit's own mouse-tracking loop does, and reliable
  either way. Any future test needing a window delegate callback should call it directly, not rely
  on posting its paired notification name.
- 2027-01-02 — App icon: `Tools/installer/make_icon.py` (Pillow) draws the same robot as
  `RobotAvatar` (body/eyes/mouth/legs, `robotPalette[0]` blue, standing still) onto the standard
  macOS 824-on-1024 rounded-square tile, at 4x then downsampled, into
  `Agent Huddle/Assets.xcassets/AppIcon.appiconset/` (all ten mac sizes, PNGs committed).
  `Tools/gen_xcodeproj.py`'s `RESOURCE_FOLDERS` list now also accepts asset catalogs: an entry
  ending in `.xcassets` is registered as ONE `folder.assetcatalog` file reference (not a plain
  `folder`), and `walk()` never descends into any `*.xcassets` directory regardless of whether it
  is named in that list. The app target needs `ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;` for
  the catalog's icon set to actually become the bundle's icon.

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
  `.vscode/launch.json`/`tasks.json` run the same script. A normal launch (no `HUDDLE_DEMO`, no
  dashboard URL saved yet) shows the demo team (no URL means demo, round 2 item A) —
  `HUDDLE_DEMO=1` still forces it; `HUDDLE_DEMO=permission|question|queue|long|empty`
  picks a variant (`Core/Demo/DemoTeam.swift`). `bash Tools/run-app.sh <variant>` (core's
  17-defect fix, item 16) launches with that `HUDDLE_DEMO` set for you, e.g.
  `bash Tools/run-app.sh question`; add `--background` (either position) to launch hidden.
  `HUDDLE_SNAPSHOT_DIR=<dir>` renders the judged
  screens offscreen to PNGs and exits; `HUDDLE_CI_HEADLESS=1` is the CI-only "stay alive, show
  nothing" mode (no status item, no popover, no `HuddleStore`/`AppSettings` even constructed) —
  never use it outside CI.
- Test (scaffold built 2026-12-25, round 2 same day — verified green on this box):
  `bash Tools/test.sh` — Core package tests on Linux/Mac (`swift test --package-path
  Tools/CorePackage`), ends with `SUMMARY: <n> passed, <m> failed`; 84/84 after core's
  17-defect fix (was 68 after round 2's scaffold, 17 at round-1 landing). `bash Tools/test-server.sh` — Python tests for
  `Server/huddle/dashboard` (auto-creates `Tools/.server-venv` with fastapi/httpx/pytest if the
  system python lacks them); 3/3. `bash Tools/test.sh`/`test-server.sh` + `python3
  Tools/gen_xcodeproj.py && git diff --exit-code -- '*.pbxproj'` are the Linux-side gates;
  `build` (xcodebuild) is `platform.build: darwin` in `.harness.json` and only runs for real in
  CI on Johnny's Mac.
- Linux Swift toolchain: `/opt/data/.local/swift/swift-6.0.3-RELEASE-debian12/usr/bin`,
  `LD_LIBRARY_PATH=/opt/data/.local/swift/shimlib`.
- Deploy: none (runs from Xcode / `Tools/run-app.sh` on his Mac).
- Verified commands (this box, 2026-12-25 round 2): `bash Tools/test.sh` (68 passed), `bash
  Tools/test-server.sh` (3 passed), `python3 Tools/gen_xcodeproj.py` (60 app + 11 test files,
  self-checks clean), `pbxcheck.py` (0 dangling refs, 0 missing file refs), `harness doctor
  --save` (test/server PASS, build FAIL as the committed `known_failure` — darwin-only). Round-1
  CI (run 51796548385) was green on a Mac build; round 2 re-verifies CI on the new head after
  this landing.
- Repo layout: `Agent Huddle/Core/**` (Foundation-only, compiled by both the app target and
  `Tools/CorePackage`, module `HuddleCore`): `Contract/` (the feed's wire types, incl.
  `StoredSession` — `docs/design/feed-contract.md` is the JSON doc), `Demo/DemoTeam.swift`
  (deterministic `HUDDLE_DEMO` feed), `Presentation/` (`StatusText` shared + `RowText`/
  `DetailText`, list/detail lanes), `Rules/` (`RequestRules`/`AttentionRules`/`GroupingRules`,
  requests/shell/feed lanes), `Auth/` (PKCE maths, auth lane), `Feed/` (client+staleness, feed
  lane), `Answer/` (`/api/ws` frame building, answer lane), `Store/` (NEW round 2, PM-owned:
  `PollingRules`/`FeedDiff`/`QueueRules`/`ColorAssignment`/`NavigationRules`/`AnswerOutcome`/
  `LinkLineText` — the pure helpers only `HuddleStore` calls). `Agent Huddle/App/**` +
  `Agent Huddle/UI/**`: SwiftUI/AppKit (`AppSettings`, `HuddleStore`, `AgentHuddleApp`/
  `AppDelegate`, `SnapshotRunner` are PM-owned; `App/Shell`, `App/Auth` incl. `SessionController`,
  `App/Answer`, `App/Feed` (NEW, feed lane), `UI/List`, `UI/Detail`, `UI/Requests`, `UI/Settings`
  are per-lane; `UI/HuddleRoot.swift` + `UI/Components.swift` are shared/PM-owned, ported from
  the MIT source). `Agent HuddleTests/**`: one suite, dual import (`HuddleCore` on Linux /
  `@testable import Agent_Huddle` in Xcode); `SnapshotRunnerTests.swift` is guarded
  `#if canImport(HuddleCore)` (empty) / `#else` (real AppKit test, Mac only). `Server/huddle/dashboard/`: the VPS feed plugin (stub feed today).
- Dashboard facts measured 2026-12-25: `/api/status` public, `auth_flows` = cookie + native_pkce, providers drain-secret + nous, version 1.1.0; every other path 401 without sign-in (real and bogus alike).
- Team data on the VPS the feed reads: `/opt/data/cache/delegation/live/<deleg>/manifest.json` + `task-N.log` (`PROGRESS: NN% — step` lines), `/opt/data/dev-team/harness/runs/`, swarm boards, `/opt/data/cache/progress`, `/opt/data/sessions/sessions.json`, `/opt/data/dev-team/registry.md` (channel → project).
- Dashboard plugins already on this box that overlap the feed: `founder-os` (`/roster`, `/stats`, `/feed`, `/conductor`, websocket `/events`; source `/opt/data/projects/founder-os`), `org-console` (`/org`), `harness` (`/runs`). The feed lane reads these FIRST and reuses or extends one where it fits (Johnny: extend the surface that exists before adding one); a new `huddle` plugin only for what none of them returns.

## Gotchas / lessons learned
- Auth lane (round-2, 2026-12-25): `App/Auth`/`UI/Settings` use AppKit/Network/Security/SwiftUI,
  none of which exist on Linux — `Tools/CorePackage` only ever sees `Core/Auth`. `AuthTests.swift`
  therefore splits like `SnapshotRunnerTests`: `#if canImport(HuddleCore)` (Linux, Core/Auth/PKCE
  only) / `#else` (Mac, `@testable import Agent_Huddle`, the real `App/Auth` coverage) — a lane
  owning both a Core and an App/UI file must do the same, and `swiftc -parse <file>` (syntax-only,
  no AppKit/Network/Security to type-check against) is the best pre-CI check available on Linux
  for the App/UI half.
- `HuddleStore` exposes `dashboardURL` but no `demoMode` get/set — a feature that needs to flip
  demo mode after launch (not just at `HuddleStore.init`) has no seam. The auth lane's Settings
  "Show demo team" switch works around this with a second `AppSettings()` instance on the same
  `.standard` suite (safe: `AppSettings` holds no state besides that suite); a
  `HuddleStore.demoMode` computed property mirroring `dashboardURL` would remove the workaround.
- `AppDelegate.applicationDidFinishLaunching` never sets `store.connectionChanged` even though
  `HuddleStore`'s own doc comment says Settings calls it after a URL save or a demo-mode toggle so
  "the app delegate rebuilds the feed, answer and session services from `AppSettings`" — until
  core wires that closure, both actions only take effect after an app restart.
- `SessionController.signIn()`'s "Cancel" doesn't need a new `HuddleStore` closure: wrap the
  listener wait in `withTaskCancellationHandler`, and cancelling the `Task` the caller is awaiting
  (`store.signInAction()`) propagates straight through and stops the loopback listener.
- The dashboard gate answers 401 for every path, real or not: never read a 401 as "route exists". Test plugin routes by mounting the router in a bare FastAPI app under the same prefix.
- The gateway cannot be restarted from inside itself. If the new plugin needs a restart to mount, that is Johnny's click in the Nous portal.
- `approvals.unattended_mode` is `approve` on this box, so real "needs permission" cards will be rare; questions are the card he will see.
- Agent logs can contain tokens: the feed caps log tails and redacts secrets before returning them. Round 2: redact through Hermes' own `/opt/hermes/agent/redact.py::redact_sensitive_text(force=True)` first (a normal import from inside the dashboard process) — its own vendor-prefixed-token mask is a PARTIAL reveal (keeps a few real secret-body characters beyond the public prefix, e.g. `ghp_ab...klmn`), so `huddle` runs its own full-strip patterns for those specific shapes BEFORE handing anything to Hermes, and its own bare `key=value`/`password=value` + URL-credential patterns AFTER (Hermes' own lowercase env-assignment pass only fires at a line start or after an underscore-joined key, missing a bare `password=x` mid-sentence). Fails closed (no terminal output, no step arguments) when the real redactor is not importable at all.
- `hermes config set plugins.enabled` replaces the whole list: read the current list and append.
- Another public app has the same name (the MIT one this look comes from). Ours has its own bundle id, so both can be installed side by side.
- A `DispatchQueue`/bare `Task` closure is NOT automatically main-actor-isolated even when it runs on the main queue — `SnapshotRunner`'s round-1 bug (18 compile errors) came from this; mark the whole type `@MainActor` and use `Task { @MainActor in ... }` for any delay, never `DispatchQueue.main.asyncAfter` inside an `@MainActor` type that touches `HuddleStore`.
- `xcodebuild`'s `build-for-testing`/`test-without-building` need an explicit `-derivedDataPath` matching whatever later step (an "App opens" check, `Tools/run-app.sh`) expects to find the built product at — the default DerivedData location is NOT `.build/xcode/...`.
- The real gateway's wire never matches a guess: before inventing a contract shape, grep `/opt/hermes` (read-only) for the actual `Params`/`Result` pydantic models and the handler that builds the dict it publishes.

## People / integrations / external context
- Johnny's Mac: `/Users/jarguelles/Documents/AgentHuddle` (repos are siblings under Documents). Apple Silicon, macOS 27.2, Xcode 27.2.
- Work dir outside the repo: `/opt/data/projects/agent-huddle-work` (`reference/` = the video, frames, contact sheet; `oss-ref/` = the MIT source; `briefs/` = lane briefs and claims).
- Open items: (1) scaffold through the harness; (2) the three unproven link items in `docs/design/link-probe.md`.
