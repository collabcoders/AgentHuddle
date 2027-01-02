# Handoff — Agent Huddle

> Task log. EVERY commit must add an entry to this file (team rule #1; the pre-commit hook enforces it). Add entries — never rewrite old ones.
> New agents: read this top-to-bottom, plus MEMORY.md, before touching code. Current state = the newest entry.
> Order: newest entry first, directly under "## Log".

## Project overview
- **Goal:** A native macOS corner widget named Agent Huddle that shows Johnny's Hermes dev team (PMs and all team members, running on the VPS), what each is doing and how far, and lets him answer questions and allow/deny in place. Looks and behaves like his reference video.
- **Stack:** Swift 5 / SwiftUI + AppKit (macOS 14+), generated Xcode project, Core as a Swift package tested on Linux; a read-only Hermes dashboard plugin (Python/FastAPI) on the VPS as the team feed.
- **How to run / test:** MEMORY.md → "Environment & how-to" (agents); RUN_LOCAL.md (Johnny's Mac)

## Log

## 2027-01-02 — PM (Johnny5), window resizing merged
- What changed: merged lane `window-resize` (0.3.0): native edge/corner resizing, scrolling body, saved size. QA and UI/UX findings fixed on 1176ede (Mac CI 479 tests green).
- Current state: on main. Harness verdict BLOCKED only on the macOS-only `build` gate, which CI covers.
- Next steps: Johnny drags an edge and a corner on his Mac; a real mouse drag cannot be tested in CI. Eye-test: a large window leaves empty space under short content.
- Blockers: none.

## 2027-01-02 — PM (Johnny5), lane window-resize reviewer fixes
- What changed: a window too big for the screen it is dragged to is fitted there (saved size kept); the user-sized window shows the normal scroll bar and flashes it when its height changes; the list title truncates before any header button is pushed out. New snapshots for the two most crowded headers at 300 pt.
- Current state: waiting for CI.
- Next steps: merge when green.
- Blockers: none.

## 2027-01-02 — PM (Johnny5), lane window-resize review fixes
- What changed: pressing an edge without dragging no longer freezes the window at that size; the maximum size follows the screen the window is dragged to; a window shrunk by a smaller screen gets its saved size back on a bigger one. Three Mac tests added.
- Current state: waiting for CI and the two reviewers.
- Next steps: merge when both are clean.
- Blockers: none.

## 2027-01-02 — window-resize lane — DONE: CI green on final SHA, snapshots checked
- What changed: nothing further — this entry records the final state. Mac CI round 3 (run
  53284906216, SHA `9b8c4e2`) is GREEN: `Executed 474 tests, with 0 failures` (base 454 + 20 this
  lane added: 6 Linux-visible `PanelPlacementTests`, 5 `AppSettingsTests`, 9 `FloatingPanelControllerTests`).
  Downloaded the `snapshots` artifact (saved to `agent-huddle-work/resize/`) and looked at
  `window`, `window-small`, `window-large`, `detail`, `list` with `vision_analyze`: the popover
  (`detail`/`list`) is pixel-identical in shape to before this lane — unaffected, as required.
  `window-small` (300x180, user-sized) shows the header/toolbar/banner fully intact and the STEPS
  label visible with its rows below the fold, as expected for a viewport shorter than the content —
  confirmed scrollable and able to reach the last row by the real `NSScrollView` test
  (`testLongDetailAtMinimumSizeIsScrollableAndReachesItsLastRow`), which a static PNG can't show.
  `window-large` (560x700, user-sized) shows the card at full window width with blank space below
  the short content — exactly the spec ("shorter content sits at the top"), not a bug. No
  clipping, overlap or cut-off text anywhere.
- Current state: `harness verify window-resize` (bare): test (314 Linux tests) and server (142)
  gates pass; `build` prints "NOT RUN — this host is linux", the brief's own stated "only red".
  Working tree clean at `9b8c4e2`, pushed.
- Next steps: none for this lane; the PM reviews the diff and merges.
- Blockers: none. Not provable headless (documented, per the brief): an actual mouse drag on a
  real edge/corner pixel-by-pixel — covered instead by real `NSWindowDelegate`/`NSPanel`
  live-resize-equivalent calls and real `NSScrollView` introspection in
  `FloatingPanelControllerTests`, never a real window on screen.

## 2027-01-02 — window-resize lane — step 3: fix Mac CI round 2 (real root cause — test helper)
- What changed: Mac CI round 2 (run 53284538203, `6a24b98`) failed with the SAME 7 failures as
  round 1, proving my round-1 guess (an AppKit notification-forwarding quirk) was wrong — calling
  the delegate methods directly changed nothing. The real cause: `FloatingPanelControllerTests`'
  `makeController(store:)` helper always builds its OWN fresh `AppSettings` internally
  (`AppSettings(suite: AppSettings.throwawaySuite())`), even when the `store` argument was built
  from an EXTERNAL `AppSettings` — so the controller persisted `windowSize`/`windowTopLeft` to a
  DIFFERENT `UserDefaults` suite than the one my 3 new tests asserted against afterward. Every
  EXISTING test using this helper never noticed, because none of them ever asserted on the
  externally-built `settings` object directly (only on `store`/controller state). Fixed the 3
  tests (`testLiveResizeEndSavesTheSizeAndThePosition`,
  `testSavedSizeSurvivesMinimizeExpandCloseReopenAndANewController`,
  `testSmallScreenClampsWithoutOverwritingTheSavedSize`) to construct
  `FloatingPanelController(settings:store:)` directly instead of through the helper — the same
  manual pattern several other tests in this file already use. `MEMORY.md`'s gotcha entry
  corrected to describe the real cause instead of the wrong guess.
- Current state: `bash Tools/test.sh` 314/314 (unaffected — Mac-only test file). `swiftc -parse`
  clean on the touched test file.
- Next steps: re-dispatch `ci.yml` on this branch, wait for green, arithmetic check, download
  snapshots, `vision_analyze`, final report.
- Blockers: none.

## 2027-01-02 — window-resize lane — step 2: fix Mac CI round 1 (didEndLiveResize test gotcha)
- What changed: Mac CI round 1 (run 53284083110, `83ec521`) BUILT clean (474 tests executed — the
  FIRST real compile of `.resizable`/`NSWindowDelegate`/the `NSObject` conformance succeeded first
  try) with 7 failures, all in 3 tests that depend on `windowDidEndLiveResize` actually saving
  `settings.windowSize`/`windowTopLeft`: `testLiveResizeEndSavesTheSizeAndThePosition`,
  `testSavedSizeSurvivesMinimizeExpandCloseReopenAndANewController`,
  `testSmallScreenClampsWithoutOverwritingTheSavedSize` — every failure was `nil` where a saved
  value was expected, meaning the delegate method's body never ran at all. Root cause: manually
  posting `NSWindow.didEndLiveResizeNotification` through the default `NotificationCenter` does NOT
  reliably reach a window's `windowDidEndLiveResize` delegate method, even though posting
  `willStartLiveResizeNotification` the same way DOES reach `windowWillStartLiveResize` (confirmed
  by the other 4 resize tests, which only depend on the START side, passing). `FloatingPanelControllerTests`'
  `resizeLive` helper now calls both delegate methods directly
  (`controller.windowWillStartLiveResize(Notification(...))`/`windowDidEndLiveResize(...)`) instead
  of posting their paired notifications — exactly what AppKit's own mouse-tracking loop does, and
  reliable either way. No production code changed; `MEMORY.md` records the gotcha.
- Current state: `bash Tools/test.sh` 314/314 (unaffected — Mac-only test file). `swiftc -parse`
  clean on the touched test file.
- Next steps: re-dispatch `ci.yml` on this branch, wait for green, arithmetic check (454 base + net
  new), download snapshots, `vision_analyze` `window`/`window-small`/`window-large`/`detail`/`list`,
  final report.
- Blockers: none.

## 2027-01-02 — window-resize lane — step 1: native resize, his-size-wins, fill/scroll, tests, docs
- What changed (brief `agent-huddle-work/briefs/resize-full.md`, binding PM design
  `docs/design/floating-window.md`'s new "Resizing" section): `Core/Rules/PanelPlacement.swift`
  gains `minimumWindowSize` (300x180 — every header already fits there, by construction, via
  `DetailHeader`'s own `ViewThatFits` fallback for the 4-robot row, so the floor needed no
  widening), `validated(_:minimum:)` for a saved `CGSize` (nil when missing/non-finite/below
  minimum, same safety `validated(_:)` for `CGPoint` already had), `openWindowSize(saved:fitToContent:)`.
  `App/AppSettings.swift` gains `windowSize: CGSize?`, same validated plist-pair pattern as
  `windowTopLeft`/`iconTopLeft`. `App/HuddleStore.swift` gains `@Published var windowUserSized:
  Bool` — window mode only, flips `true` the MOMENT a live drag starts and stays true forever.
  `App/Shell/FloatingPanel.swift`: the window panel's style mask gains `.resizable` (native
  edge/corner resize, no hand-made handles — the icon panel never gets it, stays fixed);
  `FloatingPanelController` is now an `NSObject` subclass (required for `NSWindowDelegate`, same
  pattern `AppDelegate` already uses for `NSPopoverDelegate`) and the window panel's own delegate:
  `windowWillStartLiveResize` sets `store.windowUserSized = true` (a plain `setFrame` — break-off,
  minimize/expand, a screen-change reclamp — never counts, only a real drag reaches this);
  `windowDidEndLiveResize` saves the landed-on size and, since resizing from the top/left moves the
  window's own top-left corner, the position too (same `iconFrameAtExpand`-clearing treatment as a
  header drag). `openAsWindow`/`expandFromIcon`/`restoreOnLaunch` all route their window size
  through a new `currentWindowSize()` (Johnny's saved size once user-sized, else fit-to-content) so
  his size is used everywhere the window opens; `NSPanel.maxSize` tracks the current screen's
  `visibleFrame` on every present and screen change; `contentHeightChanged`/`applyPendingHeight`
  both guard on `!store.windowUserSized` — a content height report can never move a user-sized
  window again. `UI/HuddleRoot.swift`: one new `isUserSizedWindow` (gated on `surface == .window`
  too, so the popover is never affected) switches the outer `.frame(width: 340)` and the scroll's
  `height: min(contentHeight, 520)` cap to fill mode (`maxWidth`/`maxHeight: .infinity`); a new
  `viewportHeight` (via `onGeometryChange` on the scroll view itself) replaces the fixed `520` for
  the scrolled-to-bottom and fade-overlay checks once user-sized, so the fade is measured against
  the REAL viewport, not the old cap. `App/SnapshotRunner.swift` gains `window-small` (detail,
  300x180) and `window-large` (detail, 560x700), both rendered with `store.windowUserSized = true`
  and a fixed `NSHostingController` frame (never fit-to-content sizing).
  Tests: 6 new Linux `PanelPlacementTests` (minimum size, `validated(_:)` for size incl. a custom
  minimum, `openWindowSize`); 5 new Mac-only `AppSettingsTests` (`windowSize` round-trip, rejects
  below minimum, clears on non-finite/nil); `FloatingPanelControllerTests` — the old exact
  style-mask assertion updated to include `.resizable` plus a `minSize` check, the icon's own
  assertion gained a `styleMask` check for the absence of `.resizable`, and 9 new tests (live-resize
  start flips `windowUserSized` immediately, live-resize end saves size+position, a user-sized
  window ignores `contentHeightChanged`, content growing/shrinking leaves a user-sized frame alone
  — through the real `windowContentHeightChanged` pipeline, not a direct call —, the header stays at
  the same pixel row at 300x180 and 600x700, a long detail at the minimum size never grows the
  window and a real `NSScrollView` scroll reaches the document's own bottom, the body fills a large
  window, a saved size survives minimize/expand/close/reopen/a brand-new controller instance, and a
  small screen clamps what's shown without touching the saved value). `docs/design/floating-window.md`
  gained the "Resizing" section (and dropped "Resizing the window" from "Not in this version");
  `README.md`/`RUN_LOCAL.md` each gained one explanatory passage; `MEMORY.md` gained two durable
  entries (the resizing architecture, and the `NSObject` conformance requirement).
  `Tools/gen_xcodeproj.py`'s `MARKETING_VERSION` bumped to `0.3.0` per the brief; regenerated, no
  other drift.
- Current state: `bash Tools/test.sh` 314/314 on Linux (was 308; +6, all Linux-visible
  `PanelPlacementTests`). `bash Tools/test-server.sh` 142/142 (unaffected — no server files
  touched). `python3 Tools/gen_xcodeproj.py` + `git diff --exit-code -- '*.pbxproj'`: only the
  expected version-bump diff, no other drift. `swiftc -parse` clean on every touched App/UI/test
  file (syntax only — AppKit type-checking needs Mac CI, per the skill's own caveat; this is the
  FIRST real compile of `.resizable`/`NSWindowDelegate`/the `NSObject` conformance change).
- Next steps: `harness verify window-resize`, dispatch `ci.yml` on this branch, wait for green,
  download the `snapshots` artifact and `vision_analyze` `window`, `window-small`, `window-large`,
  `detail`, `list` (saved to `agent-huddle-work/resize/`), final report.
- Blockers: none yet — the real mouse-drag-on-an-edge interaction itself cannot be proven headless
  (documented as such in the final report, per the brief).

## 2027-01-02 — PM (Johnny5), lane window-crop
- What changed: two Mac-only tests that reproduce Johnny's report (window mode, PM with a long checklist: top and bottom cut off).
- Also changed: the window reads its content height with `onGeometryChange` (the preference it used before never reached the controller, so the window kept the popover's height), and the content is pinned to the top even when it is taller than the window.
- Current state: both tests were red on a4685ba (window stuck at 400 pt for content of 130 to 453 pt); green with the fix on d2a5ec2 (454 tests). Version 0.2.1.
- Next steps: merge; Johnny checks it on his Mac.
- Blockers: none.

## 2027-01-02 — PM (Johnny5), installer merged
- What changed: merged lane `installer` (0.2.0: app icon, `Tools/make-installer.sh`, `installer.yml`). On top: the script quits a running copy before opening the disk image, because the app has no Quit command and Finder will not replace a running app; README corrected to match; lane-only push trigger removed from `installer.yml` (manual dispatch only).
- Current state: lane CI and installer runs green on 9c28c29. Harness verdict BLOCKED only on the macOS-only `build` gate, which CI covers.
- Next steps: Johnny builds and installs it on his Mac. That is the first run of the Apple Development signing path (CI signs ad hoc).
- Blockers: none.

## 2027-01-02 — PM (Johnny5), installer scope
- What changed: MEMORY.md records Johnny's answer: the installer is for his own Macs, so no notarization and no public release.
- Current state: lane `installer` in progress.
- Next steps: land the lane, send him the DMG.
## 2027-01-02 — installer lane — DONE: both workflows green on final SHA, artifacts checked
- What changed: nothing further — this entry records the final state. `installer.yml` (run
  53272977254) and `ci.yml` (run 53272987432), both dispatched on `9c28c29` (the `__file__` fix),
  came back green: `installer.yml` — build (universal, ad hoc signed, never touched the Keychain),
  `hdiutil verify` valid, `/Applications` link present, inner app signature verified, the Release
  build (first one this app has ever run) stayed up 8s headless and produced all 20 snapshots,
  icon rendered with `sips`; `ci.yml` — `Executed 452 tests, with 0 failures` (unchanged from
  base — this lane added no Swift tests), server plugin tests, app-opens, Linux `pbxproj`
  generator drift check all green. DMG: `dist/Agent-Huddle-0.2.0.dmg`, 1,706,582 bytes (~1.63 MB),
  `lipo -archs`: `x86_64 arm64`. dmgbuild `1.6.7` (pinned, via `uv run --no-project`). Downloaded
  the `dmg`/`icon-preview`/`snapshots` artifacts, saved to
  `/opt/data/projects/agent-huddle-work/installer/` (DMG, `icon-preview.png`, `snapshots/`).
  `vision_analyze`: the CI-compiled icon (extracted from the real `.icns` with `sips`, not just
  the source PNG) matches the design with no asset-catalog corruption at 256px downscaled to
  128/32; `Tools/installer/background.png` is a flat plain grey with one arrow, no text; a sample
  UI snapshot (`list.png`) renders cleanly.
- Current state: `python3 Tools/gen_xcodeproj.py` + `git diff --exit-code`: no drift on this head.
  `harness verify installer` (bare): test 308/308, server (142, via the full suite) pass, `build`
  prints "NOT RUN — this host is linux" as expected. Working tree clean at `9c28c29`.
- Next steps: none for this lane; the PM removes the `push: branches: [harness/**/installer]`
  trigger from `installer.yml` at merge time and reviews the diff.
- Blockers: none.

## 2027-01-02 — installer lane — step 3: fix dmgbuild `__file__` crash (CI round 1)
- What changed: CI round 1 (run 53272333872, `d08757e`) failed at the "Build the DMG" step:
  `dmg_settings.py` computed its own directory with `os.path.dirname(os.path.abspath(__file__))`,
  but dmgbuild `exec()`s the settings file without ever setting `__file__` in its namespace —
  `NameError: name '__file__' is not defined`. Fixed: `installer_dir` now comes in as a second
  `-D installer_dir=<path>` define from `Tools/make-installer.sh`, read the same way as `-D app=`,
  instead of being derived inside the settings file.
- Current state: `bash -n Tools/make-installer.sh` clean. `bash Tools/test.sh` 308/308,
  `bash Tools/test-server.sh` 142/142 (both unaffected). `harness verify installer` (bare, took
  the shared build lock itself): test/server gates pass (308 tests, 26 files), `build` prints
  "NOT RUN — this host is linux" as expected — the brief's own stated "only red".
- Next steps: push, re-dispatch `installer.yml`, dispatch `ci.yml` on this branch (it doesn't run
  on lane branches by itself), wait for both green, download artifacts, `vision_analyze` them.
- Blockers: none.

## 2027-01-02 — installer lane — step 2: make-installer.sh, dmgbuild settings, CI workflow, docs
- What changed: `Tools/make-installer.sh` (macOS only, `set -euo pipefail`) — Release universal
  build (`ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO`, `-destination 'generic/platform=macOS'`,
  `-derivedDataPath .build/installer`, `CODE_SIGNING_ALLOWED=NO`), logged to a file with the
  `error:`/`BUILD FAILED` lines printed on failure; signs with `--options runtime` (first Apple
  Development identity, same lookup as `run-app.sh`, or ad hoc — `--adhoc` skips the Keychain
  lookup entirely, never falls through silently like `run-app.sh`'s disposable debug build does);
  checks both archs (`lipo -archs`), `codesign --verify --deep --strict`, the
  `CFBundleShortVersionString`, and the icon (`CFBundleIconFile`/`CFBundleIconName` + a real
  `.icns` in Resources) before packing, failing loudly on any miss; combines
  `Tools/installer/background.png`/`@2x` into one retina TIFF with `tiffutil -cathidpicheck`
  (falls back to the plain PNG if `tiffutil` is missing); builds
  `dist/Agent-Huddle-<version>.dmg` with `dmgbuild` pinned to `1.6.7` through
  `uv run --no-project --with dmgbuild==1.6.7` (clear message if `uv`/`~/.local/bin/uv` is
  missing); removes an older DMG of the same name first; prints the path and "Drag Agent Huddle
  to Applications"; opens it unless `--no-open`. `Tools/installer/dmg_settings.py`: volume name
  `Agent Huddle`, UDZO/APFS, app + `/Applications` link, fixed 600x400 icon-view window (no
  toolbar/sidebar/status bar/pathbar), 128px icons, reads the app path from `-D app=` (no other
  dmgbuild secrets/options). `Tools/installer/make_background.py` (Pillow) draws a flat mid-light
  grey background with one plain arrow, no text (tuned after `vision_analyze` flagged the first
  pass — `#ADACB0` — as too light for white Finder labels in dark mode; settled on `#8C8C90`,
  ~6:1 contrast for black labels and ~3.4:1 for white). `.github/workflows/installer.yml`:
  `workflow_dispatch` (same `hosted` checkbox/`runs-on` expression as `ci.yml`) plus
  `push: branches: ["harness/**/installer"]` (PM removes at merge — a workflow absent from main
  can't be dispatched yet); `permissions: contents: read`, no release/tag trigger, no secrets;
  builds with `--adhoc --no-open` (never touches the Keychain on Johnny's own runner); verifies
  the DMG itself (`hdiutil verify`, attach `-nobrowse -readonly` under `$RUNNER_TEMP`, checks the
  `/Applications` symlink and the inner app's signature, copies the app out, always detaches via
  `trap ... EXIT`); runs that Release build headless for 8s then again with
  `HUDDLE_SNAPSHOT_DIR`, both killed by PID only, exactly as `ci.yml`'s own steps; renders the
  `.icns` to a PNG with `sips`; uploads the DMG, icon PNG and snapshots as artifacts. No identity
  name, token or home-folder listing is ever printed (public repo). README gained an `## Install`
  section before `## Run it` (build command, drag to Applications, quit-before-replace, no Dock
  icon, the other-Mac Gatekeeper "Open Anyway" case) without touching Johnny's own intro
  paragraphs; `RUN_LOCAL.md` gained a matching "Build the installer DMG" section with the Mac
  path. `MEMORY.md`: durable facts on why ad hoc in CI, why no AppleScript, the background's
  contrast reasoning, and the asset-catalog wiring from step 1.
- Current state: `bash -n Tools/make-installer.sh` clean; the installer workflow's YAML parses
  and every `run:` block passes `bash -n` (checked offline with a local PyYAML script, no CI round
  spent). `bash Tools/test.sh` 308/308, `bash Tools/test-server.sh` 142/142 — both unaffected
  (no Swift/server source touched this lane). `python3 Tools/gen_xcodeproj.py` + `git diff
  --exit-code`: no drift.
- Next steps: `harness verify installer`; dispatch `installer.yml` and `ci.yml` on this branch;
  wait for both green; download the DMG/icon/snapshot artifacts and look at them with
  `vision_analyze`; save copies to `/opt/data/projects/agent-huddle-work/installer/`; final
  report.
- Blockers: none.

## 2027-01-02 — installer lane — step 1: app icon (Pillow) + asset catalog wiring
- What changed: `Tools/installer/make_icon.py` (Pillow, Linux) draws the app's robot — same
  proportions as `RobotAvatar` in `Agent Huddle/UI/Components.swift` (body, two eyes, mouth, two
  legs), `robotPalette[0]` blue, standing still — on an 824x824 rounded-square tile (radius 185,
  `huddleBackground` dark grey with a subtle vertical gradient) centred on a 1024 transparent
  canvas; drawn at 4x and downsampled. Writes all ten mac `AppIcon.appiconset` sizes (16-512,
  1x/2x) from one 1024 master. New `Agent Huddle/Assets.xcassets/Contents.json` (catalog) and
  `AppIcon.appiconset/Contents.json` (standard mac image list). `Tools/gen_xcodeproj.py`:
  `RESOURCE_FOLDERS = ["Assets.xcassets"]`, registered as ONE `folder.assetcatalog` file
  reference (not a plain `folder`) in the app group and the app target's Resources phase;
  `walk()` now also excludes any `*.xcassets`-suffixed dir generically, not just the named one;
  app settings gained `ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;`. `MARKETING_VERSION` bumped
  to `0.2.0`. Looked at the rendered icon with `vision_analyze` at 1024/128/32px (first pass was
  too small/plugin-like — body height bumped from 0.34x to 0.46x of the canvas, leg corner radius
  softened from a near-square 1pt-equivalent to 0.18x the leg width); final pass: well centred, no
  clipping, face legible down to 32px.
- Current state: `python3 Tools/gen_xcodeproj.py` + `pbxcheck.py`: 0 dangling refs, 0 missing file
  refs, app target lists `Assets.xcassets` as a resource, no other drift. `bash Tools/test.sh`
  308/308 (unaffected — Python/resource-only change). `bash Tools/test-server.sh` unaffected, not
  yet re-run this step.
- Next steps: `Tools/make-installer.sh` (build, sign, verify, dmgbuild), `Tools/installer/`
  (dmg_settings.py, background.png via make_background.py), `.github/workflows/installer.yml`,
  docs, then dispatch CI on this branch.
- Blockers: none.

## 2027-01-02 — PM (Johnny5), server test environment
- What changed: `Tools/test-server.sh` also installs `ruamel.yaml`. A Hermes update made its redactor import it, so one server test failed on the VPS. Test environment only: the live feed runs in Hermes' own Python, where the redactor loads (checked).
- Current state: server tests green again. Lane `installer` (drag-to-Applications disk image) is in progress.
- Next steps: land the installer lane.
- Blockers: none.

## 2026-12-27 — PM (Johnny5), README description
- What changed: the README intro is replaced with Johnny's own text, byte-exact. Do not reword it.
- Current state: docs only, no code touched.
- Next steps: none.
- Blockers: none.

## 2026-12-27 — PM (Johnny5), README
- What changed: `README.md` added, images in `docs/images/`. `agent-live.png` and `question-live.png` are Johnny's own screenshots, unedited; the other four are CI snapshots of the demo team (run 52138796450; `permission.png` cropped at a card edge).
- Current state: docs only, no code touched.
- Next steps: re-export the four snapshots when those screens change.
- Blockers: none.

## 2026-12-27 — PM (Johnny5), floating window landed
- What changed: lane `window` merged. The panel breaks off the tray into a window above all apps, minimizes to the agent's robot, and returns to the tray on close.
- Current state: Mac CI on the merged code green (run 52138796450, 452 tests, 0 failures); Linux 308 tests; QA and UI/UX reviews: LAND, no blockers. The harness `build` gate cannot run on this box, the Mac run replaces it.
- Next steps: Johnny tries on his screen what tests cannot prove (dragging, clicks, corners, staying on top of other apps). Known, small: with a full-screen app in front, "finished" notifications still appear although the window or robot is visible (`handleFinished`); a request in the first 0.5 s after launch can flash the tray panel.
- Blockers: none.

## 2026-12-27 — PM (Johnny5), break-off height
- What changed: the window keeps the popover's height at break-off until its content reports its own (it shrank to 400 pt for a moment). One test.
- Current state: PM review of fix round 1 done; CI and the landing reviews run on this commit.
- Next steps: merge, push.
- Blockers: none.

## 2026-12-27 18:08 — window lane — PM fix round 1 DONE: CI green, all 15 items, snapshots checked
- What changed: nothing further — this entry records the final state. All 15 PM-review items
  from `window-fix1.md` are done (see the 17:30 entry for the per-item breakdown, plus 17:45/
  17:52/18:00 for the three real-Mac-only bugs that round found and fixed: a stale test
  expectation, and `NSHostingView` quietly auto-resizing the panel via its own `sizingOptions`
  until explicitly set to `[]`).
- Current state: Mac CI green on `3118c4f` (run 52138355390): `Executed 451 tests, with 0
  failures` (base 438 + 13 this round added/net-changed). `bash Tools/test.sh` 308/308 on Linux
  throughout. `harness verify window` (bare): test/server gates pass (308 tests), `build` prints
  "NOT RUN — this host is linux" as expected. Downloaded and looked at all five
  window/icon snapshots again: the window header shows minimize (not break-off) before the X,
  content renders cleanly; all four icon screens show the mascot fully visible, correctly
  coloured, the "?" badge unclipped and layered on top, same as before this round (this round's
  fixes were all AppKit-internal, invisible in a still PNG).
- Next steps: none for this lane; the PM reviews the diff.
- Blockers: none.

## 2026-12-27 18:00 — window lane — PM fix round 1d: Mac CI round 3 (real fix — sizingOptions)
- What changed: Mac CI round 3 (run 52137665350, `6c84baa`) — same 596pt, bit-for-bit, even
  after the `intrinsicContentSize` override. That ruled out Auto Layout/intrinsic-size as the
  mechanism; re-reading the brief's own item 3 again, the actual missed detail was simpler:
  `NSHostingView` (recent SDKs) has its OWN `sizingOptions` property, mirroring
  `NSHostingController`'s, defaulting to auto-fitting its window to SwiftUI's ideal size — never
  actually set to `[]` on the hosting view itself in the earlier rounds (only ever set on the
  old `NSHostingController`, before this round replaced it). Set `hostingView.sizingOptions = []`
  on both panels' hosting views (kept the `intrinsicContentSize` override too, harmless defense
  in depth).
- Current state: `bash Tools/test.sh` 308/308 (unaffected — Mac-only file). Re-dispatching Mac CI.
- Next steps: Mac CI, snapshots, final report.
- Blockers: none.

## 2026-12-27 17:52 — window lane — PM fix round 1c: Mac CI round 2 (same 2 failures persisted)
- What changed: Mac CI round 2 (run 52137381514, `1ce0bca`) — `translatesAutoresizingMaskIntoConstraints`
  did NOT stop it; the same two tests still landed on 596pt. `NSHostingView`'s auto-resize hook
  runs independent of that flag (it reports SwiftUI's own ideal size through
  `intrinsicContentSize`, not through Auto Layout constraint participation). Fixed for real this
  time: `HuddleHostingView` overrides `intrinsicContentSize` to report `NSView.noIntrinsicMetric`
  on both axes — nothing left to auto-resize to. `HuddleRoot`'s own content-height reporting
  (`TotalHeightKey`/`contentHeightChanged`) is a separate SwiftUI-preference mechanism, untouched
  by this.
- Current state: `bash Tools/test.sh` 308/308 (unaffected — Mac-only file). Re-dispatching Mac CI.
- Next steps: Mac CI, snapshots, final report.
- Blockers: none.

## 2026-12-27 17:45 — window lane — PM fix round 1b: Mac CI round 1 fixes (3 test failures)
- What changed: Mac CI round 1 (run 52137000722, `9f5c862`) BUILT clean, 451 tests, only 3
  failures: `testModePersistsAcrossControllerInstancesViaSettings` was simply stale (it expected
  the OLD pre-item-8 behavior, a fresh controller instance picking up the saved mode on its own —
  updated to match item 8: a fresh instance starts `.closed`, only `restoreOnLaunch()` reopens
  the saved mode). The other two (`testHeightChangeIsAppliedOnTheNextMainLoopTurnNotSynchronously`,
  `testNonFiniteOrNonPositiveHeightsAreIgnored`) found a REAL bug `swiftc -parse` and the Linux
  gate can't see: `NSHostingView`, when actually laid out (as it is once really on a real panel,
  unlike the offscreen snapshot renderer), silently resizes the WINDOW to its own intrinsic
  content size — exactly the AppKit auto-sizing item 3 was trying to eliminate by dropping
  `NSHostingController`. Fixed: `hostingView.translatesAutoresizingMaskIntoConstraints = true` on
  both panels' hosting views, so only this file's own `setFrame` calls ever move them.
- Current state: `bash Tools/test.sh` 308/308 (unaffected — Mac-only files). `swiftc -parse`
  clean. `python3 Tools/gen_xcodeproj.py` + `git diff --exit-code`: no drift. Re-dispatching Mac
  CI.
- Next steps: Mac CI, look at the five new snapshots, final report.
- Blockers: none.

## 2026-12-27 17:30 — window lane — PM fix round 1: items 1-14 (AppKit defects CI can't see)
- What changed (PM review of 59752f8, 15 items):
  1. `openAsWindow` always uses the popover's place, never a saved position (that's launch-only);
     `AgentHuddleApp.breakOffToWindow` now computes the popover CONTENT's own screen frame
     (`window.convertToScreen(view.convert(view.bounds, to: nil))`), not the popover window's
     frame (which includes the arrow).
  2. `MascotIcon.contentSize` is the one real-content-size constant (padding, jump, badge
     included) — the icon panel, every `PanelPlacement` call and the view's own `.frame` all use
     it; the robot itself stays 44pt.
  3. Both panels use a plain `HuddleHostingView` (`NSHostingView` subclass, `acceptsFirstMouse`
     true) as `contentView` instead of `NSHostingController`/`preferredContentSize` — AppKit
     never sizes either panel; the window content is pinned to the top
     (`.frame(maxHeight: .infinity, alignment: .top)`).
  4. `presentWindow` sets the mode BEFORE showing (so a height reported during the first layout
     pass isn't dropped) and schedules one more height-apply right after; `contentHeightChanged`
     ignores non-finite/<=0 heights and always applies on the NEXT main-loop turn, never inside
     the SwiftUI layout pass that reported it.
  5. "Not moved" is no longer an exact-frame compare (a height change while open broke it):
     `PanelPlacement.minimize` now takes `exactIconFrameIfUnmoved: CGRect?`; the controller
     remembers the icon's frame at expand and forgets it in `windowDidFinishDragging`/a new
     break-off, never on a height change alone.
  6. Rounded corners + the window's own drop shadow now come from `NSVisualEffectView`'s PUBLIC
     `maskImage` (stretchable, cap insets = radius) in `HuddleVisualEffect` — the private
     `NSWindow` KVC code and its own wrong MEMORY.md gotcha are gone; `hasShadow = true` is set
     explicitly on the window panel.
  7. Positions save immediately in `presentWindow`/`presentIcon` and after a re-clamp, not only
     after a drag.
  8. The controller always starts `.closed` (a saved `.window`/`.icon` mode under
     `HUDDLE_BACKGROUND`, which never calls `restoreOnLaunch()`, no longer leaves a tray click
     doing nothing); `restoreOnLaunch`/`launchAction` read `settings.panelMode` directly; a
     popover opened during the 0.5s launch delay is closed first; closing still saves `.closed`.
  9. `DetailHeader` uses `ViewThatFits(in: .horizontal)` (the plain robots row first, the
     `ScrollView` only as a fallback) so the header stays draggable around the robots; same
     popover look.
  10. The icon's tool tip is now `NSView.toolTip` on `DragHandleNSView` (plus
      `allowsToolTipsWhenApplicationIsInactive` on the icon panel) — SwiftUI's `.help` never
      showed on a hit-testing-off view in a panel that's never key.
  11. `ignoresMouseEvents = false` explicit on the icon panel — a click between the robot's legs
      no longer falls through to the app underneath.
  12. The drag tracks the window's TOP-LEFT corner (`setFrameTopLeftPoint`), not its origin, so a
      height change arriving mid-drag can't make the window jump.
  13. `MascotIcon`'s avatar gets `.id(mascot.mood)` — the jump always starts/stops cleanly on a
      mood change instead of possibly continuing a stale animation.
  14. `showAttention` checks `.window`/`.icon` BEFORE the menu-bar-hidden check — both stay
      visible over a full-screen app and must never fall back to a notification just because the
      menu bar itself is hidden.
  Also: every `W`-numbered/brief-numbered reference this lane had left in code comments is gone
  (plain prose instead); the "Sound / compact / settings" doc comment is back directly above
  `HeaderControls`, not the unrelated `HuddlePanelSurface` enum above it.
- Current state: `bash Tools/test.sh` 308/308 (was 306; net +2 — several `minimize` tests were
  rewritten for the new signature, plus 10 new controller/placement tests for items 1, 2, 4, 5,
  7, 8, 10, 11, 12). `swiftc -parse` clean on every touched file. `python3 Tools/gen_xcodeproj.py`
  + `git diff --exit-code`: no drift (no new files this round).
- Next steps: item 15's RUN_LOCAL.md/MEMORY.md are both done in this commit too; Mac CI next,
  then look at the snapshots.
- Blockers: none.

## 2026-12-27 17:16 — window lane — DONE: CI re-confirmed green on the final pushed SHA
- What changed: nothing further — this entry just records that Mac CI (run 52134951408) is
  green on `9e11e1c` (the docs-only commit that is now HEAD): `Executed 438 tests, with 0
  failures`. `harness verify window` (bare, not under `flock`): test/server gates pass (306
  tests), `build` prints "NOT RUN — this host is linux", exactly as expected on this box.
- Current state: ready for the PM's review of the diff and the snapshots; branch pushed through
  `9e11e1c`.
- Next steps: none for this lane; the PM merges.
- Blockers: none.

## 2026-12-27 17:10 — window lane — DONE: CI green on final SHA, RUN_LOCAL.md/MEMORY.md updated
- What changed: `RUN_LOCAL.md` section 3 gained three plain sentences on break off (the window
  button), minimize (the robot icon), and close (X/Esc/⌃⌥A, reopens exactly how it was left).
  `MEMORY.md` gained a durable architecture entry for the whole feature (`PanelPlacement`/
  `MascotRules`/`FloatingPanel(Controller)`/the header drag areas/`RobotAvatar`'s jump params)
  plus the `maskImage` KVC gotcha this lane hit on real Mac CI. No code changes this step.
- Current state: Mac CI green on `416fd14` (run 52134433982): `Executed 438 tests, with 0
  failures` (base 381 + 57 this lane added). `bash Tools/test.sh` 306/306 on Linux throughout.
  Every new snapshot (`window`, `icon-working`, `icon-working-top`, `icon-done`, `icon-asks`)
  looked at with `vision_analyze`: all clean (minimize button in the window header, correct
  content, robots fully visible/coloured/dimmed correctly, the jump-top pose clearly separated
  from its shadow, the "?" badge unclipped, grey background filling edge-to-edge after the one
  fix this lane made).
- Next steps: none for this lane; report follows for the PM's review of the diff.
- Blockers: none.

## 2026-12-27 17:03 — window lane — CI GREEN (run 52133880925), icon background fix
- What changed: Mac CI round 3 (run 52133880925, `6d18b30`) is GREEN: `Executed 438 tests, with
  0 failures` (base 381 + 57 this lane added: 12 `MascotRulesTests`, 28 `PanelPlacementTests`,
  6 `AppSettingsTests`, 11 `FloatingPanelControllerTests`). Downloaded the `snapshots` artifact
  and looked at every one with `vision_analyze`: `window.png` shows the minimize button (not
  break-off) plus sound/compact/settings/close, the six demo rows render correctly, no clipping.
  All four icon screens show the robot fully visible, correctly coloured/dimmed, the jump-top
  pose clearly separated from its ground shadow, and the "?" badge fully visible and unclipped
  — but the mid-grey background only covered the SwiftUI content's own intrinsic width, leaving
  white strips on both sides of the 140pt canvas (the host view's frame was forced to 140pt but
  nothing told the content to expand to fill it). Fixed: `.frame(maxWidth: .infinity, maxHeight:
  .infinity)` before `.background(Color(white: 0.5))` in `SnapshotRunner.renderIcon`.
- Current state: `bash Tools/test.sh` 306/306 (doc/snapshot-only change). Re-dispatching Mac CI
  once more to regenerate the four icon PNGs with the fix and confirm visually.
- Next steps: Mac CI, re-check the icon snapshots, `RUN_LOCAL.md`/`MEMORY.md`, final report.
- Blockers: none.

## 2026-12-27 16:58 — window lane — step 5c: guard maskImage KVC (Mac CI round 2)
- What changed: Mac CI round 2 (run 52133594693, `2eb6aff`) BUILT clean and ran 438 tests — the
  whole feature's first real compile succeeded first try apart from one thing: every
  `FloatingPanelControllerTests` case that builds a real window panel crashed with
  `setValue:forUndefinedKey:` for `maskImage` — this SDK's `NSWindow` no longer exposes that
  undocumented KVC property at all (`responds(to:)` for `setMaskImage:` returns false here).
  `FloatingPanel.swift`'s `applyRoundedCorners` now checks `responds(to:)` before calling
  `setValue(forKey:)`; on an SDK where it is gone, the panel still gets its clear background and
  `clipShape`-rounded SwiftUI content, just without the window's own drop shadow following the
  rounded corners (documented deviation — see the final report).
- Current state: `bash Tools/test.sh` 306/306 (unaffected — Mac-only file). Re-dispatching Mac CI.
- Next steps: Mac CI, download snapshots, look at each, `RUN_LOCAL.md`/`MEMORY.md`, final report.
- Blockers: none.

## 2026-12-27 16:52 — window lane — step 5b: fix ambiguous CGFloat.nan (Mac CI round 1)
- What changed: Mac CI round 1 (run 52133468283, `7945398`) failed to build:
  `AppSettingsTests.swift:46` had the same `ambiguous use of 'nan'` issue the Linux gate already
  caught and fixed in `PanelPlacementTests.swift` earlier — missed this one occurrence. Fixed:
  `CGPoint(x: CGFloat.nan, y: 0)` instead of `.nan` (ambiguous between `Foundation.CGFloat.nan`
  and `Swift.Double.nan` once both are in scope). Grepped the rest of `Agent HuddleTests/` for
  the same shape; none left.
- Current state: `bash Tools/test.sh` 306/306 (unaffected — Mac-only file). Re-dispatching Mac CI.
- Next steps: Mac CI, download snapshots, look at each, fix whatever else it finds (expected —
  first real compile of the whole feature), `RUN_LOCAL.md`/`MEMORY.md`, final report.
- Blockers: none.

## 2026-12-27 16:50 — window lane — step 5: snapshots + Mac-only controller tests
- What changed: `App/SnapshotRunner.swift` — 5 new screens (item 8): `window` (the list, with
  the window-mode header via `huddlePanelSurface`), `icon-working`/`icon-working-top` (frozen at
  ground / at the top of the jump via the new `huddleFreezeAtJumpTop` env value), `icon-done`,
  `icon-asks` — all four icon screens render `MascotIcon` directly (no `HuddleRoot` chrome) on a
  mid-grey background with margin, per the brief, so a clipped robot would be visible.
  `Core/Rules/PanelPlacement.swift` gained `popoverDidCloseShouldHaltPolling(mode:)` (the
  `popoverDidClose`-fires-after-break-off gotcha, now a pure/Linux-tested decision instead of an
  inline check); `App/Shell/FloatingPanel.swift` gained `currentWindowPanel`/`currentIconPanel`
  test-only introspection. New `Agent HuddleTests/FloatingPanelControllerTests.swift` (Mac-only,
  `#if canImport(HuddleCore)` split like `SnapshotRunnerTests`): panel properties (styleMask,
  level, collectionBehavior, `canBecomeKey`/`canBecomeMain`, the icon's transparency), the full
  mode cycle (closed, window, icon, window, closed), `onModeChanged` firing on every transition,
  mode persisting across controller instances via `AppSettings`, the "window never moved since
  opened from icon" exact-icon-restore case, `setPanelOpen` kept true after a late
  `popoverDidClose` (now expressed through the new pure function), Esc/hot-key decisions against
  real (never shown) controller state. Every controller in this file gets no-op
  `showPanel`/`hidePanel`/`makeKeyAndFront` closures and a throwaway-suite `AppSettings` — never
  a real window on screen, never `.standard`.
- Current state: `bash Tools/test.sh` 306/306 (was 305; +1 Linux-visible
  `testPopoverDidCloseOnlyHaltsPollingWhenActuallyClosed`; `FloatingPanelControllerTests` itself
  is Mac-only, outside the Linux-compiled `HuddleCore` package). `swiftc -parse` clean on all
  touched files. `python3 Tools/gen_xcodeproj.py` + `git diff --exit-code`: the new test file
  registered, no other drift.
- Next steps: Mac CI (first real compile of the whole feature — build + test + snapshots),
  download and look at every new PNG, fix whatever CI finds, `RUN_LOCAL.md`/`MEMORY.md` updates,
  final report.
- Blockers: none.

## 2026-12-27 16:40 — window lane — step 4: app delegate wiring
- What changed: `App/AgentHuddleApp.swift` — constructs `FloatingPanelController` alongside
  `HuddleStore`, wires `store.openAsWindow`/`minimizeWindow`/`windowDragEnded`/
  `windowContentHeightChanged`/`closePopover` to it; `breakOffToWindow()` (W1: captures the
  popover's on-screen frame, closes it, opens the window there); `bringToFront()` (W8: tray
  click/reopen/notification all route through `PanelPlacement.bringToFrontAction`); `closePanel()`
  (W4/W7: `closePopover()` now routes to whichever surface — popover, window, icon — is actually
  open); `hotKeyPressed()`/`togglePopover()` rewritten over `PanelPlacement.hotKeyAction`/
  `bringToFrontAction`; `showAttention` gained the window/icon branches (W9); the key monitor now
  also reads first-responder/Esc from the floating WINDOW when it is key
  (`panelController.keyEventWindow`), and Esc there minimizes instead of closing
  (`PanelPlacement.escMinimizesWindow`); `popoverDidClose` now only resets `setPanelOpen(false)`
  when the mode is actually `.closed` (fixes the brief's own named gotcha: it fires right after
  `breakOffToWindow`'s own `performClose`, which must never flip polling back to slow underneath
  the just-opened window); launch now goes through `PanelPlacement.launchAction` (W10: reopens
  exactly how it was left — popover, window or icon — `HUDDLE_BACKGROUND` unchanged).
  `App/Shell/PanelFocus.swift` gained `focusWindow(_:)` (the window surface's own version, no
  `NSPopover` wrapping it); `App/Shell/FloatingPanel.swift`'s `makeKeyAndFront` default now calls
  it (so expanding/opening the window also activates the app and focuses it, same as the
  popover).
- Current state: `bash Tools/test.sh` 305/305 (unaffected — App-layer AppKit files, never
  compiled by the Linux `HuddleCore` package). `swiftc -parse` clean on all four touched files
  (syntax only). `python3 Tools/gen_xcodeproj.py` + `git diff --exit-code`: no drift (no new
  files this step).
- Next steps: new snapshots (`window`, `icon-working`, `icon-working-top`, `icon-done`,
  `icon-asks`), Mac-only `FloatingPanelController`/`HuddleStore` tests, then Mac CI (the FIRST
  real compile of all of this — expect several rounds fixing real type errors `swiftc -parse`
  cannot catch, per the skill's own warning).
- Blockers: none.

## 2026-12-27 16:25 — window lane — step 3: UI surfaces + FloatingPanel (NSPanel/controller)
- What changed:
  - `UI/Components.swift` — `RobotAvatar` gained `jumpHeight: CGFloat = 2` (default = today's
    look) and `jumpTiming: (up:down:)?` (nil = today's single `.easeInOut(0.5)`; the icon passes
    `(0.35, 0.35)` ease-out-up/ease-in-down). The jump always settles at ground level when
    `active` goes false (the phase list collapses to `[0]`, the only phase left to animate to)
    and respects Reduce Motion (`accessibilityReduceMotion`) and a new snapshot-only
    `huddleFreezeAtJumpTop` environment value (freezes at the TOP of the jump instead).
  - `UI/MascotIcon.swift` (new) — the minimized panel's whole content (W5/W6): just the robot,
    the lime "?" badge while `.asking`, generous top padding so the 12pt jump/badge/shadow are
    never clipped, `.help(mascot.title)` for the tooltip.
  - `UI/HuddleRoot.swift` — `HuddlePanelSurface` environment value (`.popover`/`.window`,
    default `.popover`); `HeaderControls` swaps the break-off button (`macwindow.on.rectangle`,
    "Open as window") for minimize (`minus`) in window mode, just before the X, which keeps
    calling `store.closePopover()` either way (W1/W4/W7). A new `TotalHeightKey` preference
    reports the WHOLE panel's height (not just the scroll content) to
    `store.windowContentHeightChanged`, window mode only — the popover's own sizing is
    untouched.
  - `UI/List/ListHeader.swift`, `UI/List/TeamScreen.swift` (`TeamHeader`),
    `UI/Detail/DetailHeader.swift`, `UI/Settings/SettingsScreen.swift` (`SettingsHeader`) — each
    gained a `HuddleDragArea` background, window mode only, scoped to just that header (never
    the whole window, so rows/scrolling/text fields below it are untouched); decorative
    Text/Spacer/dot parts get `.allowsHitTesting(false)` so they don't swallow the drag's
    mouse-down, while every real control (buttons, the detail header's mini robots) stays as-is.
  - `App/HuddleStore.swift` — `openAsWindow`/`minimizeWindow`/`windowDragEnded`/
    `windowContentHeightChanged` closures (set by the app delegate next step); `var mascot`.
  - `App/Shell/FloatingPanel.swift` (new) — `DragHandleNSView` (manual `mouseDown`/
    `mouseDragged`/`mouseUp` via `NSEvent.mouseLocation`, `PanelPlacement.isDrag`'s 3pt
    threshold, never `isMovableByWindowBackground`/`performDrag`) + `HuddleDragArea`
    (`NSViewRepresentable` seam) + `HuddleVisualEffect` (`.popover`/`.behindWindow`/`.active`) +
    `FloatingPanel` (`NSPanel` subclass, `[.borderless, .nonactivatingPanel]`, `canBecomeKey`
    true for the window / false for the icon, `canBecomeMain` always false) +
    `FloatingPanelController` (`@MainActor`, owns both panels + `mode`, every AppKit side effect
    behind a settable closure so a test never puts a real window on screen; break off, minimize/
    expand incl. the "window never moved since opened from icon" exact-icon-restore case, close,
    launch restore, height change keeping the top edge via `PanelPlacement.heightChanged` +
    `invalidateShadow()`, screen-change re-clamp, rounded corners via the `maskImage` KVC
    property so the window's drop shadow follows the corners).
- Current state: `bash Tools/test.sh` 305/305 (unaffected — every file this step touched is
  SwiftUI/AppKit, never compiled by the Linux `HuddleCore` package). `swiftc -parse` clean on
  all nine touched/added files (syntax only — these need Mac CI for a real type-check, per the
  skill's own caveat). `python3 Tools/gen_xcodeproj.py` + `git diff --exit-code`: the two new
  files registered, no other drift.
- Next steps: app delegate wiring (construct `FloatingPanelController`, route the popover's
  break-off/minimize/close/hot-key/Esc/new-request/`popoverDidClose` through it per the spec),
  new snapshots (`window`, `icon-working`, `icon-working-top`, `icon-done`, `icon-asks`), Mac-only
  controller tests, Mac CI.
- Blockers: none.

## 2026-12-27 16:10 — window lane — step 2: AppSettings + HuddleStore seam
- What changed: `App/AppSettings.swift` — `panelMode`/`windowTopLeft`/`iconTopLeft` as plain
  plist values (`PanelMode.from(stored:)`/`PanelPlacement.validated` for the unknown/missing/
  non-finite rules); `App/HuddleStore.swift` — `openAsWindow`/`minimizeWindow` closures next to
  `closePopover` (set by the app delegate, `closePopover` keeps its name and keeps routing to
  whichever surface is open), `var mascot: Mascot` (W6, reads `MascotRules.mascot(for:
  dismissedAt:)`). `Core/Rules/PanelPlacement.swift` also gained the brief's "put the decisions
  in a pure function too" pieces: `bringToFrontAction`/`hotKeyAction`/`escMinimizesWindow`/
  `launchAction` (tray click, ⌃⌥A incl. the "already focused minimizes" twist, Esc, launch —
  all pure, over `PanelMode` alone).
- Current state: `bash Tools/test.sh` 305/305 (was 300; +5 decision tests). `swiftc -parse`
  clean on `AppSettings.swift`/`HuddleStore.swift`/`AppSettingsTests.swift` (the two App-layer
  files are Xcode-only; this is syntax-only, same as the brief notes). `AppSettingsTests.swift`
  new, `#if canImport(HuddleCore)`-guarded like `SnapshotRunnerTests` (empty on Linux, a real
  round-trip suite on Mac, always on a throwaway suite). `python3 Tools/gen_xcodeproj.py` +
  `git diff --exit-code`: the new test file registered, no other drift.
- Next steps: `RobotAvatar` jumpHeight/timing + Reduce Motion + the freeze-at-jump-top
  environment value, `UI/MascotIcon.swift`, the header break-off/minimize button + drag area,
  `App/Shell/FloatingPanel.swift`, app delegate wiring, new snapshots, then Mac CI.
- Blockers: none.

## 2026-12-27 16:00 — window lane — step 1: MascotRules + PanelPlacement (pure, Linux-tested)
- What changed: `Core/Rules/MascotRules.swift` (W6 — which robot the minimized icon shows: an
  open request oldest-first, else the `.working` agent with the latest `workingSince` (nil =
  oldest, ties keep feed order), else the last `.done`/`.failed` agent by `updatedAt`, else the
  most recently updated agent of any other state, else the neutral empty-list robot) and
  `Core/Rules/PanelPlacement.swift` (the spec's placement rules: `screen(for:among:)` —
  largest-overlap else nearest; `clamp`; `minimize`/`expand` mapping the window's/icon's own
  top-right corner, with the "window never moved since opened from the icon" exact-restore
  case; `heightChanged` keeping the top-left corner and shifting up only if the bottom would
  leave the screen; `isDrag` (3pt click-vs-drag threshold); `validated` rejecting non-finite
  saved points; `PanelMode` with an unknown/missing stored value reading as `.closed`) — both
  pure Foundation (`CGRect`/`CGPoint`/`CGSize` bridge through Foundation on Linux too), no
  AppKit, so both compile and run on this Linux box.
- Current state: `bash Tools/test.sh` 300/300 (was 266; +34: 12 `MascotRulesTests`, 22
  `PanelPlacementTests` covering every rule above plus two screens, a screen left of the main
  one (negative x), the display-gone fallback, and the open/minimize/open/minimize-same-position
  then window-moved-icon-follows sequence). `python3 Tools/gen_xcodeproj.py` + `git diff
  --exit-code` on the pbxproj: the two new files registered, no other drift. `swiftc -parse`
  clean on both.
- Next steps: `AppSettings` (panelMode/windowTopLeft/iconTopLeft), `HuddleStore` seam
  (openAsWindow/minimizeWindow), `RobotAvatar` jumpHeight/timing + Reduce Motion, the header
  break-off/minimize button + drag area, `App/Shell/FloatingPanel.swift` (the NSPanel/controller
  itself), app delegate wiring, new snapshots, then Mac CI.
- Blockers: none.

## 2026-12-27 15:31 — PM (Johnny5), floating window spec
- What changed: docs only. `docs/design/floating-window.md`: Johnny's ask verbatim and decisions W1-W10 (panel breaks off the tray into a window above all apps, minimizes to the agent's robot, close returns it to the tray).
- Current state: not built yet; one harness lane (`window`) starts from this commit.
- Next steps: lane green on Mac CI, PM review of the diff and the snapshots, merge, push.
- Blockers: none.

## 2026-12-26 22:07 — PM (Johnny5), review of round 6
- What changed: prose about secrets is dropped by a stricter rule (`_safe_line`, checked on the whole line before shortening): `attack4.py` found 8 of 26 sentence shapes leaking, and 26 of the 67 `attack2.py` commands leaked when quoted in a sentence; both 0 now. 1373 of the last 1500 real PM first lines are still shown. The newest update wins over an older PROGRESS line, Markdown marks are removed, short sentences are filled up to 120 characters.
- Current state: see the CI run for this commit.
- Next steps: merge to `main`, copy to `/opt/data/plugins/huddle/dashboard`, restart the dashboard.
- Blockers: none.

## 2026-12-26 22:45 — pm-activity round 6: real-box timing, Tools/test.sh green
- What changed: no code. Measured `build_feed()` real-box time on the real `/opt/data`, 3 steady
  runs each: BEFORE (parent commit 58607b3) ~0.016s, AFTER (this branch) ~0.033-0.044s — the
  extra `session_turn_leases`/last-message/200-row-per-PM reads roughly double the time, still
  far inside the "polled every few seconds" budget, 3 real groups both times. `bash Tools/test.sh`
  (the Swift CorePackage, Linux-buildable): 266 passed, 0 failed.
- Current state: `bash Tools/test-server.sh` 132/132 (both ways), `attack.py`/`attack2.py`/
  `attack3.py` seeds 41-45 unchanged at 0, `Tools/test.sh` 266/266.
- Next steps: Mac CI (`workflow_dispatch` on `ci.yml`) on the final SHA, report per item.
- Blockers: none.

## 2026-12-26 22:30 — pm-activity round 6 item 6: docs (feed-contract.md, README.md)
- What changed: `feed-contract.md`'s `steps: [HuddleStep]` field gained a 2-line note (PM rows
  now populate it too, built from the current turn, `[]` only while nothing has happened yet).
  `Server/huddle/README.md` gained a 3-line "Round 6" section pointing at `pm_is_working`/
  `pm_turn_activity`.
- Current state: `bash Tools/test-server.sh` 132/132 green, docs match the code.
- Next steps: real-box `build_feed` timing before/after, `Tools/test.sh`, CI, report per item.
- Blockers: none.

## 2026-12-26 22:20 — pm-activity round 6 item 5: StepRow shows 2 lines, tail truncation
- What changed: `Checklist.swift`'s `StepRow` text was `.lineLimit(1)`/`.truncationMode(.middle)`
  — fine for a short "Run git status" label, but round 6 items 2-3 now put real sentences there
  ("Gates pass, moving on to the next file.", cut near 110 characters). Changed to `.lineLimit(2)`/
  `.truncationMode(.tail)` so a sentence reads naturally instead of being chopped from the middle.
- Current state: one-line Swift change; no test referenced the old modifiers directly.
- Next steps: item 6 (docs), real-box `build_feed` timing before/after, `Tools/test.sh`, CI.
- Blockers: none.

## 2026-12-26 22:10 — pm-activity round 6 items 1-4: live PM state, steps and status line
- What changed (Johnny's own complaint: a PM "just says working for a long time"):
  - **Item 1**: `pm_is_working` — a running delegation always wins; otherwise a LIVE row in
    `session_turn_leases` (keyed by `compression_lineage_root`, matching how the gateway writes/
    renews/releases it) decides directly, replacing the plain 5-minute activity window that made
    a PM read "working" minutes after it had actually replied (its last activity WAS its own
    reply, always "recent"). When that table cannot be read at all, `_last_message_is_final_reply`
    falls back: the session's own LAST message, a finished assistant reply
    (`finish_reason='stop'`, no `tool_calls` — mirrors `session_rules/turns.py::
    OPEN_TURN_TAIL_ROLES`), means NOT working regardless of recency; anything else (still
    mid-turn) falls back further to the plain activity window, same as before.
    `pm_state_and_working_since` now takes `is_working` directly from the caller (no `now`
    param); `working_since`'s own rule is unchanged.
  - **Item 2**: `pm_turn_activity` builds PM steps from the CURRENT TURN ONLY — every message
    strictly after the latest REAL user row (`_is_real_user_turn_row`, mirrors the gateway's own
    `isUserTurn`: `role='user'` and `display_kind` None/''/'steer'; any other `display_kind` — a
    producer notice, an internal notification, … — is synthetic and never starts a turn). An
    assistant message with BOTH text and tool calls gives one sentence step (`kind: "other"`, its
    first sentence cut near 110 characters at a word boundary); tool calls give the existing
    constant `_step_label` labels, consecutive identical ones collapsing into one. A bare "Run a
    command"/"Call a tool" drops when the turn has any sentence step; when the list is too long,
    tool steps drop first, sentence steps are kept. `vision_analyze`/`execute_code` got their own
    kinds+phrases ("Look at an image"/"Run a script" — previously both read "Delegate a task"
    alongside `delegate_task`). When the turn is over, its steps stay, plus the final reply's own
    first sentence as the last step.
  - **Item 3**: status line priority — a PROGRESS line from the CURRENT turn; else the newest
    sentence step; else "working"/"Waiting for you" by state. Percent is now ONLY ever from the
    current turn (or a turn that just finished, since that is the same window) — the OLD
    `pm_progress` 200-row backward scan (which could read ACROSS turn boundaries) no longer feeds
    status_line/percent at all, fixing the brief's own example (a stale "live test passed" line
    while the PM had already started a new message).
  - **Item 4**: every sentence (a PROGRESS line, a step sentence, the final reply) goes through
    `_safe_sentence` — `redact()` unchanged by it or DROP, never shown masked. Without Hermes: no
    sentence steps or PROGRESS text at all, constant tool labels only (a bare percent NUMBER is
    kept either way — never sensitive on its own). `pm_turn_activity`/`pm_is_working` read ONLY
    `role`/`timestamp`/`finish_reason`/`display_kind`/`tool_calls`/`content` of ASSISTANT rows,
    bounded to the last 200 — never user text, tool results, or any reasoning column.
  - New shared `build_pm_agent_row` replaces the duplicated PM-row-building code at both
    insertion sites in `build_feed`.
  - 17 new tests, 7 existing `pm_state_and_working_since` tests updated for its new signature.
- Current state: `bash Tools/test-server.sh` 132/132 green (both with Hermes importable and
  blocked). `attack.py`/`attack2.py`/`attack3.py` (seeds 41-45, run via `PYTHONPATH` since the
  scripts' own hardcoded old-worktree path is gone and they must not be edited) all unchanged at
  0.
- Next steps: item 5 (the Swift `StepRow` line-limit), item 6 (docs), real-box `build_feed` timing
  before/after, `Tools/test.sh`, CI.
- Blockers: none.

## 2026-12-26 21:39 — PM (Johnny5), live test passed
- What changed: nothing in code. Johnny answered a real Slack question from the app: the panel opened by itself, the app opened its answer socket at 21:39:01 UTC and the question resolved in the same second, with no Slack button press logged.
- Current state: sign-in, live feed, auto-open and answering questions work live. NOT proven live: Allow/Deny cards (the VPS auto-approves commands) and the notification shown over a full-screen app.
- Next steps: none open. Johnny chose a 10-minute question timeout; it is set on the VPS.
- Blockers: none.

## 2026-12-26 21:28 — PM (Johnny5), Slack questions never reached the app
- What changed: no app code. On the VPS, `dashboard.sessions` is now `gateway` and the dashboard was restarted. Undo: set it to `legacy` and restart the dashboard.
- Current state: sign-in and the live feed work. A read-only `session.resume` straight to the gateway returned `subscription_id` and `prompts`. NOT proven: the same through the signed-in app, the panel opening by itself, an answer sent from the app.
- Next steps: Johnny checks that the red message is gone, then answers a real question in the app.
- Blockers: none.

## 2026-12-26 21:17 — PM (Johnny5), paste and mistyped dashboard address
- What changed: `EditMenu` gives text fields ⌘V/⌘C/⌘X/⌘A; sign-in checks `GET /api/status` before opening the browser, because the hosting answers an unknown address with a "right back" page that retries forever; the demo team is labelled in the panel.
- Current state: see the CI run for this commit. ⌘V in the real panel is unproven, because CI must stay invisible.
- Next steps: Johnny's first sign-in, then a real question.
- Blockers: none.

## 2026-12-26 19:36 — PM (Johnny5), "Xcode says running but nothing happens"
- What changed: a launch now opens the panel (`LaunchRules`), as does opening the app again. `PanelAnchor` hangs it from the top-right corner when macOS isn't showing the menu-bar icon. The unit-test host is now headless; before, it ran the full app on Johnny's Mac.
- Current state: see the CI run for this commit. The panel on a real screen is unproven, because CI must stay invisible.
- Next steps: Johnny runs it from Xcode; then the first sign-in.
- Blockers: none.

## 2026-12-26 10:22 — PM (Johnny5), feed installed on the VPS
- What changed: all five round-two lanes are on `main`; the `huddle` plugin is installed in `/opt/data/plugins/huddle` and enabled in `plugins.enabled`. The manifest hides its dashboard tab.
- Current state: Mac CI green on `371f879` (372 tests). The installed copy loads through Hermes' own mount code and the real feed decodes in Swift. NOT proven: a real sign-in, the hot mount in the running gateway, a real question answered from the app.
- Next steps: Johnny signs in; the PM raises a real question in Slack and he answers it in the app.
- Blockers: none.

## 2026-12-26 10:05 — PM (Johnny5), review of the integration pass
- What changed: tokens are bound to the client's server (`SessionController.accessToken(for:)`, used by every service); reopening the panel after a failed sign-in no longer polls the error sentence away; Retry restarts the timer.
- Current state: Linux gates below; the three new tests are Mac-only, so Mac CI decides.
- Next steps: merge lane `server`, then main, then install the plugin and test live.
- Blockers: none.

## 2026-12-25 21:10 — integration pass — items 6, 11: RUN_LOCAL.md signing + first sign-in
- What changed: item 6 — "regenerate the project only if a file was added" is a discipline this
  whole pass already followed (checked `python3 Tools/gen_xcodeproj.py` + `git diff --exit-code`
  after every step; only regenerated/committed the pbxproj when a file was actually added — none
  of items 1-10 added one, so the pbxproj is untouched this entire run). `RUN_LOCAL.md` corrected
  for signing: added a paragraph explaining what `Tools/run-app.sh`'s codesign step actually does
  and why (Apple Development identity = stable across rebuilds, one Keychain prompt; ad hoc =
  derived from the binary's own contents, changes every build, may re-prompt each time; a signing
  failure never stops the run). Item 11 — new "Sign in for real" section, step by step: open
  Settings, paste the URL (placeholder only, never a real one), Sign in, what the browser shows
  (dashboard's own native PKCE page, then a "close this tab" page), what the app shows after
  (Connected/green, button becomes Sign out), a table mapping every one of `SessionController
  .message(for:)`'s sentences (plus the Keychain-save-failed one) to what it actually means,
  Cancel's behavior, and the origin-change-signs-out-first behavior (item 5).
- Current state: `bash Tools/test.sh` 260/260 (docs-only, no code touched). Item 12 (report: every
  live-test-only part) is the brief's last remaining item.
- Next steps: write the final report, re-run `test.sh`/`test-server.sh` one more time, dispatch
  Mac CI on the final SHA, confirm green + arithmetic, look at every snapshot with
  `vision_analyze`.
- Blockers: none.

## 2026-12-25 21:09 — integration pass — item 10: demo-first — no Keychain read before a URL is saved
- What changed (`briefs/r4-integrate.md` item 10): found a real violation by tracing the code —
  `SessionController.init` (`App/Auth/SessionController.swift`) called `tokenStore.load() != nil`
  UNCONDITIONALLY to seed `SignedInSignal.isActive`, and `AppDelegate.applicationDidFinishLaunching`
  (`App/AgentHuddleApp.swift`) constructs a `SessionController` (over a REAL `KeychainTokenStore`)
  on every launch regardless of demo mode — so a fresh install with no dashboard URL ever saved
  still did one real Keychain read (`SecItemCopyMatching`) at launch, before Johnny had done
  anything at all. Fixed by gating that one line on `!settings.dashboardURL.isEmpty` — a returning
  user (URL already saved, this launch or an earlier one) still gets the real check, so Settings
  still shows "Sign out" the instant it opens for someone who's actually signed in; a brand-new
  install touches nothing until he saves a URL.
  Verified the other two demo-first guarantees already hold, same trace: no network call — demo
  mode's `buildServices()` (`App/AgentHuddleApp.swift`) returns `(nil, nil, nil)` whenever
  `settings.dashboardURL.isEmpty`, and `HuddleStore.start()` no-ops without a `feedSource`. No
  notification question — `HuddleStore.resetFeedForCurrentConnection` assigns the demo feed
  directly (`feed = DemoTeam.feed(...)`), never through `FeedDiff`/`applyMergedFeed`, so even a
  demo variant that already shows an open request (e.g. `HUDDLE_DEMO=permission`) never fires
  `onNewRequest`/`showAttention`/`Notifier.notify` for it — nothing ever asks for notification
  permission until a REAL request arrives through an actual poll.
- Current state: RED test first — `testInitNeverReadsTheTokenStoreWhenNoDashboardURLIsSavedYet`
  (via the `loadCallCount` counter added to `FakeTokenStore` for item 7) — plus
  `testInitStillReadsTheTokenStoreOnceAURLIsSaved` proving the returning-user path is unchanged.
  `swiftc -parse` clean. `bash Tools/test.sh` 260/260 (Linux, unaffected — Mac-only file).
- Next steps: item 11 (RUN_LOCAL.md first sign-in, step by step), item 12 (report: every
  live-test-only part).
- Blockers: none.

## 2026-12-25 21:08 — integration pass — items 7, 8, 9: SessionController.refresh safety
- What changed (`briefs/r4-integrate.md`, "Added after the review of auth 1e01463", all in
  `SessionController.refresh`): item 7 — `baseURL` is now validated and captured ONCE, in
  `refresh`'s own synchronous prelude, BEFORE `Task { ... }` even exists (was the first line
  INSIDE the task body, read from `self.settings` lazily) — between creating that task and it
  actually running, Johnny could save a different dashboard URL, and a refresh started for the
  OLD session must never send its token to a NEW host; also added `guard !Task.isCancelled,
  self.tokenStore.load() == session` right before the network call, on top of the existing
  post-call check. Item 8 — new `refreshTaskGeneration` (a count, bumped by every new refresh AND
  by `signOut()`): each task's own `defer` now only clears `self.refreshTask` when its captured
  generation still matches — comparing `self.refreshTask` itself doesn't work, since by the time
  an OLD task's `defer` runs, that slot may already hold a NEWER task (started after `signOut()`
  cleared the old one); without this, an old, cancelled refresh's cleanup could drop a genuinely
  in-flight newer refresh's slot, letting two refreshes race on one rotating token (which signs
  Johnny out). Item 9 — the "someone else already moved on, return their newer token" branch now
  also requires `PKCE.sameOrigin(current, baseURL)` (current = `settings.dashboardURL` read NOW,
  `baseURL` = the one THIS refresh was made for) before handing back `newer.accessToken`; if the
  origin changed too, that newer session belongs to a DIFFERENT server — throws `.notSignedIn`
  instead of handing a token to a client still talking to the old one.
  `AuthTests.swift`'s `FakeSessionTransport.releaseRefresh()` upgraded from a single held
  continuation to a list (two refreshes held open at once, item 8's own test needs it) plus
  `resetHold()`/`releaseOldestRefresh()` (FIFO); `FakeTokenStore` gained `loadCallCount`.
- Current state: one test per item (all using a transport held open, per the brief):
  `testRefreshRechecksTheStoredSessionRightBeforeTheNetworkCall` (item 7 — proves the
  pre-network-call recheck runs via an extra `tokenStore.load()` call — the EXACT task-creation
  race itself has no deterministic window a black-box unit test can provoke; listed under item 12
  below), `testAnOldCancelledRefreshsCleanupNeverClearsANewerRefreshsSlot` (item 8 — an old,
  cancelled refresh released while a newer one is still genuinely in flight never lets a third
  caller start a redundant concurrent refresh), `testNewerSessionIsReturnedOnlyWhenItsOriginStill
  MatchesTheOneThisRefreshWasMadeFor` (item 9). `swiftc -parse` clean. `bash Tools/test.sh`
  260/260 (Linux, unaffected — all Mac-only).
- Next steps: item 6 (regenerate the project only if a file was added; RUN_LOCAL.md correction —
  folded into item 11), item 10 (demo-first proof), item 11 (RUN_LOCAL.md first sign-in), item 12
  (report).
- Blockers: none.

## 2026-12-25 21:03 — integration pass — item 5: saving another origin rebuilds once
- What changed (`briefs/r4-integrate.md` item 5): new `HuddleStore.signOutWithoutRebuild: () ->
  Void = {}` — the same `sessionController.signOut()` as `signOutAction`, deliberately WITHOUT the
  `connectionChanged()` rebuild. `AppDelegate` wires it to `sessionController.signOut()` alone.
  `SettingsScreen.saveURL()`'s origin-change branch now calls `store.signOutWithoutRebuild()`
  instead of `store.signOutAction()` before saving the new URL — `store.dashboardURL`'s own
  setter (which runs right after, same call) already triggers the one rebuild that matters, for
  the NEW origin; calling `signOutAction()` there too rebuilt services (and started a poll) TWICE
  — once, wastefully, for the origin about to be abandoned. Signing out still happens before the
  URL changes (unchanged — the logout call still targets the OLD server), and the state still
  ends on signed out once the new origin's own poll finds no session there either (r3's fix).
- Current state: `swiftc -parse` clean on all three touched files. `bash Tools/test.sh` 260/260
  (Linux, unaffected — new coverage is 2 Mac-only `HuddleStoreTests`:
  `signOutWithoutRebuild` never triggers `connectionChanged`; the real origin-change SEQUENCE
  (`signOutWithoutRebuild()` then the `dashboardURL` setter) triggers `connectionChanged` exactly
  once).
- Next steps: items 7-9 (`SessionController.refresh` safety — baseURL captured before the Task,
  generation-numbered slot clearing, origin-checked token handout), item 6, 10, 11, 12.
- Blockers: none.

## 2026-12-25 21:02 — integration pass — item 3: settled prompts, with the real PromptRules.merging
- What changed (`briefs/r4-integrate.md` item 3): added the two deferred tests `wire`'s r3 brief
  documented but couldn't write against the then-stub `PromptRules.merging` (now real, landed by
  the `prompts` lane): `testSettledPromptCardIsGoneOnOnChangeEmptyWithoutWaitingForAPoll` (a prompt
  shown via `onChange`, then `onChange([:])` with NO poll in between — the card is gone
  immediately) and `testTheSamePromptOverSeveralRealPollsIsAnnouncedOnce` (the same prompt across
  several real polls fires `onNewRequest` exactly once). Both pass as-is against the current
  `HuddleStore`/real `PromptRules.merging` — the wire-lane fix (merging over `lastRawFeed`, never
  `self.feed`) already made this correct; this item was "write the test now that the real function
  exists," not a new code fix.
- Current state: `swiftc -parse` clean. `bash Tools/test.sh` 260/260 (Linux — new tests are
  Mac-only `HuddleStoreTests` additions).
- Next steps: item 5 (one rebuild on an origin-changing URL save), items 6-12.
- Blockers: none.

## 2026-12-25 21:01 — integration pass — item 4: use FeedClientError.isSignedOut
- What changed (`briefs/r4-integrate.md` item 4): `LinkStateErrorRules.isSignedOut` now checks
  `feedError.isSignedOut` (the feed lane's own precise, per-case accessor, added after the merge)
  instead of matching `feedError == .signedOut` directly — the board-contract stopgap from round
  2/3 is no longer needed now that the real accessor exists.
- Current state: existing `StoreRulesTests` coverage (`testIsSignedOutMatchesTheFeedClientsOwn
  SignedOutCaseEvenThoughItDoesNotConform`, `testIsSignedOutFalseForEveryOtherFeedClientError`)
  already exercises this behaviour and still passes unchanged (`feedError.isSignedOut` and
  `feedError == .signedOut` agree on every current case) — no new test needed, both Linux-testable
  files. `bash Tools/test.sh` 260/260.
- Next steps: item 3 (settled-prompts test with the real `PromptRules.merging`), item 5, 6-12.
- Blockers: none.

## 2026-12-25 21:00 — integration pass — item 2: Return key obeys the unseen-command rule
- What changed (`briefs/r4-integrate.md` item 2, correction applied — `charactersPerLine`, not
  `wrapThreshold`): `HuddleStore` gains `@Published var expandedCommandIds: Set<String>` +
  `setCommandExpanded(_:for:)` — the ONE place that set is ever written. `allow(_:)`'s guard now
  also requires `!RequestRules.allowBlockedByUnseenCommand(request.summary, expanded:
  expandedCommandIds.contains(request.id))`, so both the Return key (`handleKey` calls `allow`
  directly) and `PermissionCard`'s own Allow button go through the exact same check on the exact
  same bit — they could never disagree before (the view kept its own private `@State`, invisible
  to the key handler). `PermissionCard.swift`: replaced `@State private var commandExpanded` with
  a computed property reading `store.expandedCommandIds` and a hand-built `Binding` that writes
  through `store.setCommandExpanded`. Cleared in `configure()` (new connection); forgotten per id
  once that id's request is gone for ANY reason (`applyMergedFeed` intersects the set against
  still-open request ids after every feed) — ids are never reused, so this is purely "never grows
  forever," not an un-blocking mechanism.
- Current state: `swiftc -parse` clean on all three touched files. `bash Tools/test.sh` 260/260
  (Linux, unaffected — new coverage is Mac-only `HuddleStoreTests` additions: Allow AND Return
  both blocked on a long unseen command then both work after expanding; a second long request
  starts blocked even after a previous one was expanded; the id is forgotten once its request
  disappears from the feed; `configure` clears the whole set). `python3 Tools/gen_xcodeproj.py` +
  `git diff --exit-code`: no drift (both touched files already registered, no new file).
- Next steps: item 4 (quick — `LinkStateErrorRules` uses `FeedClientError.isSignedOut`), item 3
  (settled-prompts test with the real `PromptRules.merging`), item 5 (one rebuild on an
  origin-changing URL save), items 6-12.
- Blockers: none.

## 2026-12-25 20:52 — integration pass — item 1: a sign-in error must not disappear
- What changed (`briefs/r4-integrate.md` item 1): `HuddleStore.poll()`'s `isSigningIn`-ignored
  branch now also calls `self.stop()` before returning (keeping `linkState` exactly as it was).
  Bug: the periodic TIMER kept running underneath an ignored (isSigningIn) poll; once that
  sign-in finished (success or failure) and flipped `isSigningIn` back to false, the very NEXT
  scheduled tick threw signedOut too and overwrote whatever sentence the sign-in itself had just
  reported (e.g. a real failure message, or `SessionController.onStateChange(.failed(...))`) with
  the generic "Not signed in" within seconds — his normal first run (demo on, URL typed, Sign in
  pressed, something goes wrong) looked like it signed in fine for a moment and then silently
  failed with the wrong message. A successful sign-in still restarts everything via `configure`
  (called once `linkState == .live`, unaffected by this).
- Current state: RED test first — `testIgnoredSignedOutPollHaltsTheTimerSoAFailedSignInsSentenceSurvives`
  (`~6.6s` real wait: lets the fast 3s-interval timer fire once while signing in, then proves a
  SECOND tick never happens by waiting past another 3s with no further poll). `swiftc -parse`
  clean. `bash Tools/test.sh` 260/260 (Linux baseline, matches the brief's "260 on Linux" — the
  new Mac-only test doesn't compile there). `bash Tools/test-server.sh` 42/42 (untouched, no
  Server/Swift changes this item).
- Next steps: item 2 (Return key / `expandedCommandIds` safety gate), then 3-12 per the brief,
  Mac CI dispatch at the end.
- Blockers: none.

## 2026-12-25 — lane `prompts` — round 4 DONE: CI green, branch pushed
- What changed: nothing further — CI round 2 (run 51844766739, SHA `0a4ddf9`) came back green:
  `xcodebuild build + test (macOS)` succeeded, `Executed 266 tests, with 0 failures`. 257 (prior
  prompts total) + 9 round-4 additions (2 for item 1, 2 for item 2, 1 for item 3, 2 for item 4, 1
  for item 5, 1 for item 6).
- Current state: branch `harness/20261225-152257-7eb7/prompts` pushed through SHA `0a4ddf9`.
  `bash Tools/test.sh` 206/206 on Linux throughout this round; Mac CI green on the final SHA.
- Next steps: none for this lane; the PM merges.
- Blockers: none.

## 2026-12-25 — lane `prompts` — round 4 step 6: fix Mac CI type-inference failure
- What changed: `App/Answer/PromptWatcher.swift` — first Mac CI round (run 51844661025) failed
  type-checking: `generic parameter 'T' could not be inferred` at `ping()`'s call into
  `firstCallOnlyContinuation`. `swiftc -parse` (syntax-only) can't catch this — it's a real-type-
  checker-only failure. Fix: explicitly annotate the closure parameter's type at the call site
  (`(completion: @escaping (Result<Void, Error>) -> Void)`) instead of leaving `T` to be inferred
  purely from the closure body's usage, which Swift's bidirectional inference couldn't resolve
  through this level of generic nesting. The test call site already had this annotation
  (`Result<Int, Error>`), which is why only production code needed the fix.
- Current state: `swiftc -parse` clean (as before — doesn't catch this class of error);
  `bash Tools/test.sh` 206/206.
- Next steps: push, re-dispatch Mac CI, wait for green, arithmetic check (257 + new), `done`.
- Blockers: none.

## 2026-12-25 — lane `prompts` — round 4 step 5: answer-path.md round-4 review section
- What changed: `docs/design/answer-path.md` — new "Round-4 review (r4-prompts.md): six remaining
  PromptWatcher bugs" section, one paragraph per item (1-6), each stating the bug and the fix in
  the same terms as the code comments.
- Current state: `bash Tools/test.sh` 206/206 (doc-only change).
- Next steps: `harness verify prompts`, then Mac CI — the first real compile of the round-4 fixes.
- Blockers: none.

## 2026-12-25 — lane `prompts` — round 4 step 4: tests for items 4, 5, 6
- What changed: `Agent HuddleTests/PromptTests.swift` — item 4:
  `testExpirySweepKeepsRunningWhileDisconnected` (`minReconnectDelaySeconds: 9_999` so no reconnect
  could possibly succeed in time — only the independent sweep loop clears the overdue prompt) and
  `testExpirySweepsOnceImmediatelyAfterAReconnectSucceeds` (`expirySweepIntervalSeconds: 9_999` so
  only the immediate post-reconnect catch-up sweep, not the periodic loop, could clear it in
  time). Item 5: `testLeavingTheWatchedSetWhileResumeIsInFlightStillDetaches` — two `watch` calls
  back-to-back with NO `await` between them (both synchronous, non-suspending methods) makes s1's
  resume provably still in flight (its rpc id sits in `pendingResumeRpcIds`, unread) when it
  leaves the watched set, deterministically, not a timing race; proves the detach still goes out
  once the reply names a subscription. Item 6:
  `testFirstCallOnlyContinuationIgnoresEveryCallAfterTheFirst` exercises the extracted guard
  directly with a fake `register` closure that deliberately calls back twice (a real
  `URLSessionWebSocketTask` can't be made to double-invoke its handler on demand) — reaching the
  assertions at all, without a crash, is the proof.
- Current state: `swiftc -parse` clean; `bash Tools/test.sh` 206/206 (unaffected — Mac-only file).
  All 6 round-4 items now have tests; 11 new `PromptWatcherTests` total this round.
- Next steps: `docs/design/answer-path.md` (matching the round-4 fixes), `harness verify prompts`,
  Mac CI (the first real compile of these fixes), fix anything it finds, `swarm post ... done`.
- Blockers: none.

## 2026-12-25 — lane `prompts` — round 4 step 3: tests for items 1, 2, 3
- What changed: `Agent HuddleTests/PromptTests.swift` — item 1:
  `testOneDropGivesExactlyOneNewConnectAndOneDoubling` (connectCount stays at 2 well past where an
  un-cancelled duplicate reconnect timer would have fired a third) and
  `testALateErrorFromTheOldConnectionAfterTheNewOneIsUpChangesNothing` (a continuously-retrying
  ping, `pingIntervalSeconds: 0`, reproduces "the ping on the dead connection fails" right around
  the same drop the read loop notices — proves the new connection survives a stale straggler).
  Item 2: `testSendFailureDuringResumeIsTreatedAsADroppedSocketNotARefusal` (`.sendFails` tears the
  WHOLE connection down, reconnects, succeeds on the next one) and
  `testResumeTimeoutKeepsPromptsOnlyARealRefusalDropsThem` (a timeout keeps `["p1"]`, contrasting
  the existing `testReAttachThatIsRefusedDropsThatSessionsStalePrompts` which already proves a
  REAL refusal still drops them). Item 3:
  `testNoFalseProblemLineWhenAddingABrandNewSessionToAHealthySocket` (records every `onProblem`
  call between adding s2 and its full attachment, asserts none of them was non-nil).
- Current state: `swiftc -parse` clean; `bash Tools/test.sh` 206/206 (unaffected — Mac-only file).
- Next steps: items 4 (expiry offline + catch-up), 5 (detach mid-flight), 6
  (`firstCallOnlyContinuation`), then `test.sh`, `docs/design/answer-path.md`,
  `harness verify prompts`, Mac CI.
- Blockers: none.

## 2026-12-25 — lane `prompts` — round 4 step 2: test fakes for items 1, 2, 6
- What changed: `Agent HuddleTests/PromptTests.swift` — `FakePromptConnection.ResumeBehavior`
  gained `.sendFails` (the `send()` call for a session's resume THROWS outright, distinct from
  `.refused`'s real error reply and `.never`'s silent timeout — round-4 item 2's three-way
  distinction needs all three). `ping()` now also fails once the connection has been
  `simulateServerDrop()`-ped, regardless of the configured `PingBehavior` — reproduces "the ping on
  the dead connection fails" for round-4 item 1's double-handling test. Test bodies for items 1-6
  not written yet (next step).
- Current state: `swiftc -parse` clean; `bash Tools/test.sh` 206/206 (unaffected — Mac-only file).
- Next steps: write the item 1-6 test bodies, then `test.sh`, `docs/design/answer-path.md`,
  `harness verify prompts`, Mac CI.
- Blockers: none.

## 2026-12-25 — lane `prompts` — round 4 step 1: PromptWatcher fixes for all 6 items (impl)
- What changed: `App/Answer/PromptWatcher.swift` — PM review `r4-prompts.md`, implementation only
  (tests next step):
  - Item 1 (every drop handled twice): `generation += 1` moved into `handleDisconnect`, as the
    FIRST thing it does (was only bumped in `stop()`). Every `try? await Task.sleep` site
    (`pingTask`, `scheduleReconnect`'s `reconnectTask`, `attemptResumeIfEligible`'s resume
    timeout) now also checks `!Task.isCancelled` after waking, not just the generation number.
    `scheduleReconnect` cancels any existing `reconnectTask` before creating a new one.
  - Item 2 (a failed send is not a refusal): `markAttachFailed` split into `markAttachRefused`
    (a real error reply — drops the session's prompts, round-3 item 7) and `markAttachTimedOut`
    (no reply at all — keeps the prompts, only sets the retry pause). A SEND failure for
    `session.resume` now calls `handleDisconnect(error:)` (the socket itself is broken), never
    either mark-function.
  - Item 3 (false problem line): `recomputeProblem`'s stranded-count now reads
    `watchedSessionIds.intersection(unattachedNotBefore.keys)` (only ids with an actual RECORDED
    failure) instead of "watched minus attached minus pending" (which counted a brand-new id that
    simply hasn't been answered yet). `watch`'s own `recomputeProblem()` call also moved to AFTER
    the attach-attempt loop, not before.
  - Item 4 (expiry stops while offline): the sweep loop (`startExpirySweepLoopIfNeeded`) now starts
    once from the first `watch()` call and is cancelled only by `stop()` — no longer tied to
    `connect()`/`handleDisconnect`. `connect()`'s success path also calls `expireOverdue(now:)`
    once immediately (a kept-across-the-drop prompt that crossed its deadline while offline
    disappears the moment the socket comes back, not up to `expirySweepIntervalSeconds` later).
  - Item 5 (subscription left behind): `handleResumeReply`'s success path, when the id already
    left `watchedSessionIds` while its OWN resume was in flight, now sends the plain detach for the
    subscription that reply just granted (`sendDetach`), instead of silently discarding it.
  - Item 6 (`sendPing` double-invoke): new `firstCallOnlyContinuation<T>` (file-scope, not
    private — `PromptWatcherTests` exercises it directly with a fake `register` closure) guards
    every completion-handler call so only the first ever resumes the continuation;
    `URLSessionPromptConnection.ping()` now goes through it instead of a bare
    `withCheckedThrowingContinuation`.
- Current state: `swiftc -parse` clean; `bash Tools/test.sh` 206/206 (unaffected — Mac-only file).
  `PromptWatcherTests` NOT updated yet for the new behaviour (next step).
- Next steps: write the item 1-6 tests (deterministic, per the brief: one drop -> exactly one
  reconnect/one doubling; a late stale error from the old connection changes nothing; a send
  failure reconnects, a timeout keeps prompts, only a refusal drops them; no false problem line
  for a brand-new id; expiry keeps sweeping offline + catches up on reconnect; leaving mid-flight
  still detaches; `firstCallOnlyContinuation` never crashes on a double call) — then `test.sh`,
  `docs/design/answer-path.md`, `harness verify prompts`, Mac CI.
- Blockers: none.

## 2026-12-25 — lane `prompts` — round 3 DONE: CI green, branch pushed
- What changed: nothing further — CI round 2 (run 51842437359, SHA `7189f5f`) came back green:
  `xcodebuild build + test (macOS)` succeeded, `Executed 257 tests, with 0 failures`. 236 (prior
  prompts total) + 21 round-3 additions: ~18 new `PromptWatcherTests` (one deterministic test per
  item 1-10, 12, 13, replacing the old luck-based suite entirely), 3 new `AnswerSocketTests`
  (item 11's resolved-id answer, item 13's percent-encoding), 2 new Linux-visible `PromptRules`
  tests (`deadline(from:)`/`ResumeOutcome.deadlines`, item 12 groundwork).
- Current state: branch `harness/20261225-152257-7eb7/prompts` pushed through SHA `7189f5f`.
  `bash Tools/test.sh` 206/206 on Linux throughout this round; Mac CI green on the final SHA. All
  13 round-3 items delivered (see the per-item log entries above and the report below).
- Next steps: none for this lane; the PM merges. `HuddleStore`/`HuddleRoot`/`AgentHuddleApp` are
  closed per board decision 18:10:17 — any cross-lane wiring happens in `r4-integrate.md`. This
  lane's `watch(sessionIds:)`/`stop()`/`onChange`/`onProblem` signatures are exactly as the frozen
  contract specifies throughout, so no integration-pass changes are expected on this lane's behalf.
- Blockers: none.

## 2026-12-25 — lane `prompts` — round 3 step 6: fix test flake from Mac CI round 1 (run 51842021689)
- What changed: `Agent HuddleTests/PromptTests.swift` —
  `testReAttachThatIsRefusedDropsThatSessionsStalePrompts` timed out on CI: `markAttachFailed`
  REMOVES the `promptsByAskedSessionId` dictionary entry (not set to `[]`) when a session's prompts
  are dropped, which is already `onChange`'s own documented contract ("a session no longer listed
  here was never attached, or has none open right now" — an absent key and an empty array mean
  the same thing). The test's `latest["s1"] == []` compared `nil` against `[]` and could never
  become true; fixed to `(latest["s1"] ?? []).isEmpty`. No production code changed — this was a
  test bug, not an implementation bug.
- Current state: `swiftc -parse` clean; `bash Tools/test.sh` 206/206. First Mac CI round
  (`db44ee1`, run 51842021689) came back with the real `PromptWatcher` rewrite COMPILING
  successfully — 257 tests executed, only this one flake.
- Next steps: push, re-dispatch Mac CI, wait for green on this SHA, arithmetic check (236 base +
  net new), then `swarm post ... done`.
- Blockers: none.

## 2026-12-25 — lane `prompts` — round 3 step 5: answer-path.md corrected for items 11 & 12
- What changed: `docs/design/answer-path.md` — the `approval.respond`/`clarify.respond` JSON
  examples and handshake steps corrected: `session_id` is the id the MATCHING `session.resume`
  reply named, never `HuddleRequest.sessionId` directly. New "Round-3 item 11" section citing
  `gateway/session_controls.py:521` (the generic per-RPC dispatcher's fresh `SessionRef`, shared by
  `resume`/`detach`/`respond`, with none of `resume`'s own compression resolution at `:924-954`
  carried over) and `session_authority.py:1549` (`live = self.sessions[ref.session_id]`, a literal
  dict-key lookup). Replaced the STALE "Reconnect, refusals, and the id mapping" section (still
  described the old continuation-based design) with a "Round-3 review" walkthrough of all 13
  items against the actual rewritten code. New "Round-3 item 12" section citing
  `gateway/session_pending_controls.py:112-123` (`PendingControls.snapshot`, the only thing that
  ever settles a no-longer-active prompt, and only as a side effect of a resume/respond call) and
  `session_prompt_ledger.py:119-120`/`:142-146` (`_late`/`_raise_refusal`'s `EXPIRED` branch —
  lazy, answer-time only, never a spontaneous notification).
- Current state: `bash Tools/test.sh` 206/206 (doc-only change, no code touched).
- Next steps: `harness verify prompts`, dispatch Mac CI (first real compile of the rewritten
  `PromptWatcher`), fix anything it finds, then `swarm post ... done`.
- Blockers: none.

## 2026-12-25 — lane `prompts` — round 3 step 4c: PromptWatcherTests items 6,7,8,9,10,12,13 + carry-overs
- What changed: `Agent HuddleTests/PromptTests.swift` — added the remaining round-3 items: item 6
  `testBackoffOnlyResetsAfterTheFirstActuallyReceivedFrame` (two connections that never produce a
  single frame before dropping, proving the backoff still doubles instead of resetting, then a
  third that DOES reply, proving the reset only happens then — measured with generous real-time
  bounds, `minReconnectDelaySeconds: 1`). Item 7:
  `testShortDropKeepsLastKnownPromptsOnChangeNeverEmptiesInBetween` (records every `onChange`
  value and asserts `[]` never appears mid-drop) and
  `testReAttachThatIsRefusedDropsThatSessionsStalePrompts`. Item 8:
  `testADeadSocketIsNoticedViaAPingThatNeverGetsItsPong` (`FakePromptConnection.PingBehavior
  .hangs`) and `testAHealthyPingNeverCausesADisconnect`. Item 9:
  `testOneUndecodableFrameIsSkippedNotFatal` and `testHandleDisconnectAlwaysClosesTheDyingConnection`.
  Item 10: `testReplayGapReattachesImmediatelyBypassingBackoff` (backoff deliberately set to ~2.7
  hours so only an immediate bypass could possibly succeed within the test's timeout). Item 12:
  `testExpireOverdueRemovesOnlyPromptsPastTheirOwnDeadline` (direct, deterministic `now:` calls —
  no sleep) and `testExpireOverdueWithNothingDueIsANoOp`. Item 13:
  `testTokenWithAPlusIsPercentEncodedInTheConnectedURL`. Carried back over (unaffected by the
  redesign, just reinserted): `testCompressionIdMappingLandsOnTheRowThatAsked`,
  `testDroppingAWatchedSessionDetachesWithoutAnEndReason`, `testTokensNeverAppearInOnProblem`,
  `testStopClosesTheConnectionAndNeverReconnectsAfter`.
- Current state: `swiftc -parse` clean; `bash Tools/test.sh` 206/206 (unaffected — Mac-only file).
  `PromptTests.swift` now has 46 `func test...` total (19 pure `PromptTests` + 27
  `PromptWatcherTests`, up from the prior suite's ~10 `PromptWatcherTests`); will show once Mac CI
  runs (236 base + however many net-new here).
- Next steps: `docs/design/answer-path.md` corrections for items 11/12 (cited lines), then
  `harness verify prompts`, then Mac CI — the FIRST real compile of the rewritten `PromptWatcher`.
- Blockers: none.

## 2026-12-25 — lane `prompts` — round 3 step 4b: PromptWatcherTests items 1, 3, 4, 5
- What changed: `Agent HuddleTests/PromptTests.swift` — `PromptWatcherTests`' `watcher()` helper
  now exposes every new init param. Item 1: replaced the old luck-based
  `testPromptArrivingLaterIsReported` (the brief's own named example of a test that "passes
  because of luck in scheduling") with `testEventArrivingBeforeTheResumeReplyIsBufferedAnd
  AppliedAfterTheSnapshot` (queues the event on the fake's FIFO BEFORE `watch` is even called —
  deterministic) and `testASettleBufferedDuringAttachWinsOverTheSnapshotThatAlsoListsIt`
  ("a settle must win over the snapshot"). Item 3:
  `testFailedAttachIsRetriedOnALaterWatchCallWithGrowingBackoff` (`TestClock`-driven, no real
  sleep) and `testNeverTwoAttachesInFlightForTheSameId`. Item 4:
  `testOnProblemCoversAStrandedSessionEvenWhileTheSocketIsUp` and
  `testOnProblemClearsOnceTheStrandedSessionAttaches`. Item 5:
  `testWatchNeverOpensASecondSocketWhileOneIsConnecting` (the new gate-controlled transport).
  `testSettledElsewhereRemovesItFromThePicture`/`testTwoSessionsOneRefusedDoesNotStopTheOther` kept
  as-is (already deterministic via `waitFor`). Items 6/7/8/9/10/12/13 and the detach/compression
  id-mapping/tokens-never-leak/stop tests were REMOVED by this same patch's broad replace range —
  restored, extended, in the next step.
- Current state: `swiftc -parse` clean; `bash Tools/test.sh` 206/206 (unaffected — Mac-only file).
- Next steps: add items 6, 7, 8, 9, 10, 12, 13's tests plus the carried-over detach/compression/
  tokens/stop tests; then `docs/design/answer-path.md`; then the gate sequence + Mac CI.
- Blockers: none.

## 2026-12-25 — lane `prompts` — round 3 step 4a: PromptWatcherTests fakes rewritten
- What changed: `Agent HuddleTests/PromptTests.swift` — `FakePromptConnection` gained
  `setResumeBehavior(_:for:)` (round-3 items 3/10's retry/replay-gap), `PingBehavior`/`ping()`
  (item 8), `pushUndecodableFrame()` (item 9, via a `QueuedItem` enum distinguishing a real frame
  from one `receive()` must throw `PromptFrameDecodeFailed` for). `FakePromptTransport` gained
  `connectedURLs` (item 13) and an `armGate()`/`releaseGate()` pair (item 5 — a slow handshake a
  test can hold open to prove `watch` never opens a second socket meanwhile). New `TestClock`
  (`@unchecked Sendable`, lock-protected) for `PromptWatcher`'s injectable `clock:` so item 3's
  per-id backoff is testable without a real sleep. `approvalPayload` gained `deadlineAt:` (item
  12); `eventFrame`'s `payload:` defaulted to `[:]` for a bare event like `session.replay_gap`.
  The actual `PromptWatcherTests` test bodies are UNCHANGED in this step (still the old suite) —
  next step rewrites them against these fakes.
- Current state: `swiftc -parse` clean; `bash Tools/test.sh` 206/206 (unaffected — Mac-only file).
- Next steps: rewrite every `PromptWatcherTests` test body for round-3 items 1-13 (deterministic
  frame ordering, no scheduling luck), then `docs/design/answer-path.md`, then the gate sequence.
- Blockers: none.

## 2026-12-25 — lane `prompts` — round 3 step 3: AnswerFrames/AnswerSocket items 11 & 13
- What changed: `Core/Answer/AnswerFrames.swift` — `approvalRespond`/`clarifyRespond`/`frame(for:
  answer:sessionId:rpcId:)` all take an explicit `sessionId` parameter now, never reading
  `request.sessionId` internally (round-3 item 11). Confirmed by reading
  `/opt/hermes/gateway/session_controls.py:521` (the generic per-RPC dispatcher builds a FRESH
  `SessionRef` straight from THAT call's own `session_id` param every time — resume's own
  compression resolution, `:924-954`, is a local reassignment that never survives past that one
  call) and `session_authority.py:1549` (`live = self.sessions[ref.session_id]`, a literal
  dict-key lookup, never re-resolved): `approval.respond`/`clarify.respond` do NOT map a
  compressed session id, so the id sent must be whichever one the MATCHING `session.resume`
  reply actually named. `App/Answer/AnswerSocket.swift` — `handshake` now returns that resolved id
  (falling back to the asked one only if a reply is shaped so oddly it carries none); `attempt`
  rebuilds the answer frame with it, post-handshake, instead of using one frame built upfront.
  `webSocketURL` (round-3 item 13, same fix as `PromptWatcher`'s): builds `percentEncodedQuery`
  itself with `+` excluded from the allowed set, instead of `URLComponents.queryItems` (which
  leaves a literal `+` alone, read by the server as a space).
  `Agent HuddleTests/AnswerTests.swift`: every `AnswerFrames.frame`/`approvalRespond`/
  `clarifyRespond` call site updated for the new `sessionId:` parameter; new
  `testApprovalRespondSendsTheSessionIdArgumentNeverTheRequestsOwn`,
  `testAnswerSendsTheResumeRepliesResolvedSessionIdNeverTheAskedOne` (new `FakeAnswerConnection
  .Reaction.okResolvedTo`), `testTokenWithAPlusIsPercentEncodedInTheConnectedURL`
  (`FakeAnswerTransport` now records `connectedURLs`).
- Current state: `swiftc -parse` clean on both touched source files and the test file;
  `bash Tools/test.sh` 206/206 (unaffected — `AnswerSocket`'s own tests are Mac-only, outside the
  Linux-compiled `HuddleCore` package; the Core-level `AnswerFrames` tests compile/run on Linux and
  are all updated for the new signature).
- Next steps: rewrite `PromptWatcherTests` end to end for the new `PromptWatcher` design (every
  round-3 item, no test that passes by scheduling luck); then `docs/design/answer-path.md`
  corrections; then the full gate sequence + Mac CI.
- Blockers: none.

## 2026-12-25 — lane `prompts` — round 3 step 2: PromptWatcher full rewrite (items 1,3-10,12,13)
- What changed: `App/Answer/PromptWatcher.swift` rewritten end to end for the PM's round-3 review
  (`r3-prompts.md`):
  - Item 1 (a prompt can be missed for good): `session.resume`'s reply is now applied
    SYNCHRONOUSLY inside the one read loop that received it (`handleResumeReply`, matched via a
    plain `pendingResumeRpcIds: [Int: String]` dict, no continuation hop through a separate
    `Task`). An event for an unknown live id is buffered (`bufferedEventsByLiveId`, bounded to
    while `pendingResumeRpcIds` is non-empty) and replayed, in order, right after that session's
    snapshot applies — a settle replayed after the snapshot still wins.
  - Item 2 (reply before anyone waits): `pendingResumeRpcIds[rpcId] = askedId` is set BEFORE
    `connection.send(...)` is awaited, not after — a side effect of dropping the
    continuation-based design for resumes entirely.
  - Item 3 (a failed attach is never retried): `unattachedRetryDelaySeconds`/`unattachedNotBefore`
    per asked id, 30s doubling to 5 min, reset on success; `watch(sessionIds:)` retries every
    STILL-watched, not-yet-attached, not-already-in-flight id on every call (driven by `wire`'s own
    per-poll calls, no separate timer) — never two attaches in flight for one id
    (`attemptResumeIfEligible`'s own guard).
  - Item 4 (refusals are silent): `onProblem` now also covers "Can't read requests for N agent(s).
    Answer those in Slack." whenever at least one watched session has no working attach and the
    socket itself is up; `recomputeProblem()` only calls `onProblem` when the message changes.
  - Item 5 (two sockets): `isConnecting` flag — `watch` only calls `connect()` when
    `connection == nil && !isConnecting && reconnectTask == nil`; never shortens a reconnect pause.
  - Item 6 (backoff never grows): `reconnectDelaySeconds`/`lastConnectFailure` reset moved from
    right after `transport.connect()` returns to the read loop's FIRST actually-received frame.
  - Item 7 (every short drop looks like new requests): `handleDisconnect` no longer clears
    `promptsByAskedSessionId` — kept until a fresh per-session snapshot REPLACES it on re-attach;
    a RE-attach that's refused (`markAttachFailed`) drops that one session's prompts.
  - Item 8 (a dead socket is not noticed): `PromptConnection.ping()` — a native WS protocol ping
    (`URLSessionWebSocketTask.sendPing`), never the JSON-RPC `gateway.ping`
    (`tui_gateway/ws.py:30-48` marks a client active for scale-to-zero, wrong signal). Every 25s;
    no pong within 10s (`pingWithTimeout`, closes first, same reasoning as `AnswerSocket
    .awaitReply`) counts as a drop.
  - Item 9: `handleDisconnect` now closes the dying connection every time. `receive()` throws a
    dedicated `PromptFrameDecodeFailed` for one undecodable frame; the read loop skips just that
    one and keeps reading — only any OTHER thrown error ends the connection.
  - Item 10 (`session.replay_gap`): re-attaches that one session immediately, bypassing the normal
    backoff (a renewal, not a failure).
  - Item 12 (expired prompts): gateway research (previous step) confirmed nothing proactively
    settles a timed-out prompt for an already-attached viewer. `deadlines: [String: Double]`
    (prompt id -> `deadline_at`, read via `PromptRules.deadline`/`ResumeOutcome.deadlines`) swept
    by `expireOverdue(now:)` every 5s in production; left internal (not `private`) so
    `PromptWatcherTests` can drive it with a controlled `now`, never a real sleep race.
  - Item 13 (`+` in the token query): `webSocketURL` now builds `percentEncodedQuery` itself with
    `+` removed from the allowed set, instead of `URLComponents.queryItems` (which leaves a
    literal `+` alone — valid in a bare query per RFC 3986, but the server's form-urlencoded
    query parsing reads it as a space, corrupting a base64 token that contains one).
  - Also added a `clock: @Sendable () -> Double` init param (defaults to `Date()...`) so tests can
    control "now" for the expiry sweep instead of racing a real one.
- Current state: `swiftc -parse` clean; `bash Tools/test.sh` 205/205 (unaffected — this file is
  Mac-only, outside the Linux-compiled `HuddleCore` package). `PromptWatcherTests` NOT updated yet
  for the new behaviour (next step) — the existing Mac-only suite reflects the OLD design and will
  need rewriting before the next Mac CI dispatch.
- Next steps: rewrite `PromptWatcherTests` with deterministic, frame-order-controlled tests for
  every item above (no test that passes by scheduling luck); then `AnswerFrames`/`AnswerSocket`
  for items 11 and 13's other socket; then `docs/design/answer-path.md` corrections; then the full
  gate sequence + Mac CI.
- Blockers: none.

## 2026-12-25 — lane `prompts` — round 3 step 1: PromptRules.deadline (brief item 12 groundwork)
- What changed: `Core/Answer/PromptRules.swift` — new `deadline(from:)` reads `deadline_at` from a
  raw prompt dict; `ResumeOutcome` gained a `deadlines: [String: Double]` field (`prompt_id` ->
  `deadline_at`, only for prompts that carry one — `HuddleRequest` itself is frozen, no room for
  this field there). Groundwork for item 12 (expiring a card locally): gateway research confirmed
  `gateway/session_pending_controls.py::snapshot` (lines ~111-123) is the ONLY thing that publishes
  `.settled` for a prompt no longer active, and it only runs when a client calls `session.resume`
  or `approval.respond`/`clarify.respond` — an already-attached, long-lived socket (this app's own)
  never spontaneously hears about a crossed `deadline_at` (`session_prompt_ledger.py:121`'s
  `is_expired` is read lazily, only when answering). `PromptWatcher` will use `deadlines` to expire
  overdue cards itself.
- Current state: `bash Tools/test.sh` 205/205 (was 203, +2: `testDeadlineReadsDeadlineAtWhenPresent`,
  `testResumeOutcomeCollectsDeadlinesOnlyForPromptsThatCarryOne`).
- Next steps: full `PromptWatcher.swift` rewrite for round-3 items 1,2,3,4,5,6,7,8,9,10,12,13; then
  `AnswerFrames`/`AnswerSocket` for items 11,13; then `docs/design/answer-path.md` corrections.
- Blockers: none.

## 2026-12-25 17:41 — PM (Johnny5), saving lane prompts after the budget stop
- What changed: work in progress committed as found, UNVERIFIED: PromptWatcher.swift written, never parsed or tested; askedSessionId(forLive:) has a wrong first branch.
## 2026-12-25 18:09 — wire lane — DONE: r3-wire.md complete, Mac CI green
- What changed: nothing further; this entry closes out `briefs/r3-wire.md`. Mac CI run
  51826755675 on `8a1073d` is green: build (`TEST BUILD SUCCEEDED`), test (`Executed 226 tests,
  with 0 failures`), server plugin (42 passed), headless app launch (8s), snapshots (13 PNGs).
  Arithmetic: 217 (prior wire total, itself 205 base + 12 r2 additions) + 9 r3 additions = 226 —
  2 `AgentCopy` field-survival tests, 3 sign-in-tracking/signed-out-halts `HuddleStoreTests`, 1
  onChange-before-first-feed test, 3 `NotifierTests` (queue/refuse/withdraw). All 7
  `r3-wire.md` items done (see the five entries below for the item-by-item detail and exact SHAs):
  item 1 (THE BLOCKER — sign-in-in-progress tracking replaces the wrong `linkState != .connecting`
  guard; a signed-out poll now halts timer+prompt watcher+clears `promptProblem`; `setPanelOpen`
  respects the halt; `signInAction` only rebuilds services on actual success), item 2 (`onChange`
  merges over the last RAW feed, never `self.feed`), items 3/4 (shared `AgentCopy` — `sessionId`
  and the feed's own `updatedAt` both survive), item 5 (`Notifier` queues while permission is
  pending), item 6 (class comment restored), item 7 (confirmed `AgentHuddleApp.swift:141`).
  Self-caught along the way (not brief items, but real): an out-of-footprint pbxproj regen (fixed
  by folding `AgentCopy` into an already-registered file, posted a `gotcha`) and a Task-scheduling
  test flake in `NotifierTests` (same class of issue as r2's flake, same fix: `async` + a short
  `Task.sleep`).
- Current state: pushed, CI green, posted `done` to the swarm board (`done.wire.180909`). Ready
  for the PM to merge. Noted, out of scope: `look`'s 17:59:42 contract for
  `RequestRules.allowBlockedByUnseenCommand`/`allowBlockedHintText` + a `HuddleStore.
  expandedCommandIds`/`setCommandExpanded` seam is explicitly "at the merge" — left for the PM's
  integration pass, not this brief.
- Next steps: none for this lane; PM merges `harness/20261225-152257-7eb7/wire` at `8a1073d`.
- Blockers: none.

## 2026-12-25 18:08 — wire lane — r3 step 6: fixed a Task-scheduling flake in NotifierTests
- What changed: first Mac CI dispatch of the footprint fix (run 51826483757 on `9a919c5`) failed
  one assertion: `testSecondNotificationQueuesWhileTheFirstGrantIsStillPendingThenBothPostOnGrant`
  saw `[]` instead of `["r1", "r2"]`. Same root cause as the earlier `HuddleStoreTests` flake
  (step 4 of r2's gates pass) — `Notifier.post`'s flush runs inside `Task { @MainActor in ... }`,
  which is NEVER synchronous even when called from the MainActor already; the fake center's
  `authorizationCompletion` closure is called directly from the (synchronous) test body, so the
  flush `Task` hadn't been scheduled yet by the time the assertion ran. Made all three
  `NotifierTests` methods `async` and added a 50ms `Task.sleep` after triggering
  `authorizationCompletion`, so the already-started flush `Task` gets a turn first.
- Current state: `swiftc -parse` clean; `bash Tools/test.sh` 191/191 (unaffected, Linux doesn't
  compile this file's Mac-only body). Re-dispatching Mac CI on this fix next.
- Next steps: push, dispatch CI, confirm green + test-count arithmetic, post `done`.
- Blockers: none.

## 2026-12-25 18:06 — wire lane — r3 step 5: footprint fix — moved AgentCopy, reverted pbxproj
- What changed: `harness verify wire` flagged the earlier `AgentCopy.swift`-as-its-own-file
  approach as OUT OF FOOTPRINT — regenerating `Agent Huddle.xcodeproj/project.pbxproj` to register
  the new file touched a path outside this lane's claimed footprint (`harness brief wire` lists
  exactly which files/dirs are claimed; the generated Xcode project isn't one of them for any
  lane — it's reconciled centrally, not per-lane). Fix: moved `AgentCopy`'s definition into
  `Core/Store/AnswerOutcome.swift` (already registered, already in-footprint, already the file
  that calls it most) instead of its own file; deleted `Core/Store/AgentCopy.swift`; reverted the
  pbxproj to its state at `7774197` (the commit before this round started touched it) via `git
  checkout 7774197 -- "Agent Huddle.xcodeproj/project.pbxproj"`. Posted a `gotcha` to the board so
  the other lanes don't hit the same trap.
- Current state: `python3 Tools/gen_xcodeproj.py` against the reverted file tree now produces
  BYTE-IDENTICAL output to the reverted pbxproj (`git diff --exit-code`: no drift, 62 app files —
  matches the pre-this-round count). `swiftc -parse` clean. `bash Tools/test.sh` 191/191
  (unchanged — same tests, just relocated). All 7 `r3-wire.md` items done, footprint-clean.
- Next steps: `harness verify wire` again, push, dispatch Mac CI, confirm green + test-count
  arithmetic, post `done`.
- Blockers: none (self-resolved before it became one).

## 2026-12-25 18:03 — wire lane — r3 step 4: item 5 (Notifier queues) + item 7 (confirmed)
- What changed (`briefs/r3-wire.md` item 5): `App/Shell/Notifier.swift`'s `askedPermission: Bool`
  replaced with `PermissionState { unknown, asking, granted, denied }` + `pendingNotifications:
  [UNNotificationRequest]`. The bug: `askedPermission` flipped true the instant the FIRST `post`
  called `requestAuthorization` — a SECOND request arriving while that OS dialog was still open
  saw "already asked" and posted immediately via `center.add`, racing (and normally losing to) the
  still-pending real grant, so it was silently dropped. Now `.unknown`/`.asking` both queue;
  `.granted` posts straight away; `.denied` never posts again this session; the first call's
  `requestAuthorization` completion flips the state and flushes the WHOLE queue (posts all if
  granted, none if refused). `removeAnswered` also prunes `pendingNotifications` for any id it
  withdraws — a request answered while its notification was still queued must never post once the
  grant finally arrives. New Mac-only `NotifierTests` (appended to `AttentionRulesTests.swift`,
  same `#if canImport(HuddleCore)` split as `HuddleStoreTests`): a `FakeNotificationCenter` holds
  the authorization completion instead of calling it, so a test controls exactly when the "grant"
  arrives — no real `UNUserNotificationCenter`, no sound, no system prompt, every `HuddleStore` on
  `AppSettings.throwawaySuite()` (never `.standard`). 3 tests: second notification queues then
  both post on grant; nothing ever posts once refused (including a third notification after the
  refusal); `removeAnswered` drops a queued one before its grant arrives.
  Item 7: confirmed — `App/AgentHuddleApp.swift:141`, `store.start()`, called unconditionally in
  `applicationDidFinishLaunching` (after the `HUDDLE_SNAPSHOT_DIR`/`HUDDLE_CI_HEADLESS` early
  returns) right after `updateButton()`; `HuddleStore.start()` itself no-ops unless `feedSource !=
  nil`, so with a saved URL (a real `feedSource` from `buildServices()`) this line genuinely
  begins polling at launch. No code change needed for item 7.
- Current state: `swiftc -parse` clean on `Notifier.swift`/`AttentionRulesTests.swift`. `bash
  Tools/test.sh` 191/191 (unchanged — the 3 new tests are Mac-only). `python3
  Tools/gen_xcodeproj.py` + `git diff --exit-code` on the pbxproj: no drift (no new files this
  step). All 7 `r3-wire.md` items now done.
- Next steps: `harness verify wire`, push, dispatch Mac CI, confirm green with the test-count
  arithmetic, post `done` on the board.
- Blockers: none.

## 2026-12-25 18:01 — wire lane — r3 step 3: item 2 — merge over the last RAW feed, not self.feed
- What changed (`briefs/r3-wire.md` item 2): new `lastRawFeed: HuddleFeed?` — the server's raw
  feed from the most recent successful poll, never anything already merged with prompts.
  `applyNewFeed` now stores it before merging; `attachPromptWatcher`'s `onChange` merges
  `lastPrompts` over `lastRawFeed` instead of `self.feed` (the bug: `self.feed` already carries
  whatever a PREVIOUS merge placed on it, and `PromptRules.merging` leaves an agent absent from
  the `prompts` dictionary untouched rather than explicitly clearing it — a request answered in
  Slack would keep its stale Allow/Deny card forever, since merging over the already-merged
  `self.feed` can never remove something `self.feed` itself still carries). Corrected the wrong
  doc comment (claimed `onChange` merges "over the currently displayed feed"). Before the first
  feed ever arrives (`lastRawFeed` nil), `onChange` only remembers the prompts, same as the brief
  asks. Reset `lastRawFeed = nil` in `configure` alongside `lastPrompts`/`promptProblem`.
  `PromptRules.merging` is still this worktree's stub (prompts' real merge lives on their own
  branch, not yet integrated here per the brief), so the actual "a stale prompt clears" behaviour
  isn't demonstrable yet — added `testOnChangeBeforeAnyPollOnlyStoresThePromptsAndNeverTouchesThe
  Feed` (what IS testable here) plus a code comment spelling out the exact 3-step test to add once
  the real merge lands (poll with empty raw requests -> onChange attaches a prompt -> poll AGAIN
  with the same empty raw shape, no new onChange -> assert the prompt is gone), for the PM's
  integration pass.
- Current state: `swiftc -parse` clean; `bash Tools/test.sh` 191/191 (unchanged — new coverage is
  one Mac-only `HuddleStoreTests` case). Items 5, 7 of `r3-wire.md` still open.
- Next steps: item 5 (`Notifier` queues notifications while permission is being asked), item 7
  (confirm + cite), then harness verify + Mac CI. Noted but out of scope for this brief: `look`
  posted a new contract (17:59:42) for `RequestRules.allowBlockedByUnseenCommand`/
  `allowBlockedHintText` + a `HuddleStore.expandedCommandIds`/`setCommandExpanded` seam, explicitly
  "at the merge" (the PM's integration pass) — not an item in `r3-wire.md`, left for then.
- Blockers: none.

## 2026-12-25 18:00 — wire lane — r3 step 2: item 1 (THE BLOCKER) — sign-in tracking
- What changed (`briefs/r3-wire.md` item 1): `HuddleStore` gains `signInAttempts` (a COUNT, not a
  bool — a cancelled attempt's cleanup running after a newer one began must not clear the newer
  one's state) + `isSigningIn`/`beginSignIn()`/`endSignIn()`. `poll()`'s catch now guards on
  `isSigningIn` instead of the r2 fix's `linkState != .connecting` (board contract, queen 17:51:
  `.connecting` does NOT mean a sign-in is running — it also covers first load, a URL save, or a
  demo switch; the old guard therefore never fired on launch-without-a-session, sign-out, or a
  cancelled/failed sign-in, since `resetFeedForCurrentConnection`/`configure` already set
  `.connecting` before that first poll ever ran). A real signed-out result now also halts: `stop()`
  (timer + in-flight poll task), `promptWatcher?.stop()`, `promptProblem = nil` — nothing to poll
  without a session, and a later poll would just overwrite the sign-in error with more noise.
  `setPanelOpen` no longer resumes the timer while `linkState == .signedOut` (opening/focusing the
  panel must not silently restart dead polling); `configure` (sign-in success) and `refreshNow`
  (Retry) still work since neither goes through that guard. `AgentHuddleApp.swift`'s
  `signInAction` wraps `sessionController.signIn()` with `beginSignIn`/`endSignIn`, and only calls
  `connectionChanged()` when `store.linkState == .live` afterward (was unconditional — wiped a
  failed/cancelled sign-in's error sentence the instant `signIn()` returned, since
  `onStateChange(.live)` is the one state `signIn()` reports synchronously on success, before
  returning, so reading `linkState` right after `await` is a reliable success signal).
- Current state: `swiftc -parse` clean on `HuddleStore.swift`/`AgentHuddleApp.swift`/
  `StoreRulesTests.swift`. `bash Tools/test.sh` 191/191 (unchanged — the new coverage is 3
  Mac-only `HuddleStoreTests`: halts polling + stops the prompt watcher + Retry resumes;
  signed-out never overrides an actually-running sign-in; `endSignIn` is a count). Items 2, 5, 7
  still open.
- Next steps: item 2 (keep the last raw feed from the server; merge `onChange` and polls over
  that, not over `self.feed`), item 5 (`Notifier` queues while permission is being asked), item 7
  (confirm + cite `store.start()`'s exact call site), then harness verify + Mac CI.
- Blockers: none.

## 2026-12-25 17:58 — wire lane — r3 step 1: items 3, 4, 6 (shared AgentCopy, class-comment placement)
- What changed (PM review of `02b451b`, `briefs/r3-wire.md`): item 6 — the `PromptWatching`
  protocol's doc comment had merged into `HuddleStore`'s own class comment (no blank line between
  them in `02b451b`, so both attached to `PromptWatching`, leaving `HuddleStore` undocumented);
  reordered so `PromptWatching`+its comment come first, then `HuddleStore`'s original comment
  sits directly above the class again. Items 3/4 — new `Core/Store/AgentCopy.swift`:
  `AgentCopy.withRemainingRequests(_:removing:)`, one shared copy both
  `AnsweredRequestFilter.removingAnswered` and `HuddleStore.removeRequestFromFeed` now call
  instead of each hand-rebuilding a `HuddleAgent` with its own field list — both had silently
  dropped `sessionId` (item 3: detaches the agent from the prompt watcher's attachment point) and
  `removeRequestFromFeed` additionally stamped `updatedAt` with the Mac's own clock instead of the
  feed's own (item 4 — dismissals compare against the feed's clock, defect 13). Regenerated
  `Agent Huddle.xcodeproj/project.pbxproj` (`python3 Tools/gen_xcodeproj.py`, 63 app files, was 62)
  since this added a new file.
- Current state: `swiftc -parse` clean on all three touched Swift files. `bash Tools/test.sh`
  191/191 (+2 new: `testWithRemainingRequestsCarriesEveryOtherFieldForward` — full-field agent,
  asserts every field but `requests`/`state` survives; `testWithRemainingRequestsReturnsTheSame
  AgentWhenNothingMatches`). Items 1, 2, 5, 7 of `r3-wire.md` still open.
- Next steps: item 1 (the blocker — sign-in-in-progress tracking + poll's signed-out halt), then
  item 2 (keep the last raw feed, merge `onChange`/polls over that), item 5 (`Notifier` queues
  while permission is being asked), item 7 (confirm + cite `store.start()`'s call site), then
  harness verify + Mac CI.
- Blockers: none.

## 2026-12-25 17:48 — wire lane — DONE: Mac CI green, brief complete
- What changed: nothing further; this entry closes out the brief
  (`/opt/data/projects/agent-huddle-work/briefs/r2-wire-full.md`), all 10 items landed across
  SHAs `1af1d5b`, `a8cca53`, `2d160c4`, `dcd8f88` (see the three entries below for the
  item-by-item detail). Mac CI run 51824181147 on `dcd8f88` is green: build (`TEST BUILD
  SUCCEEDED`), test (`Executed 217 tests, with 0 failures`), server plugin (42 passed), headless
  app launch (8s, no crash), snapshots (13 PNGs rendered). Arithmetic: base 205 (the merged tree
  before this lane's test additions) + 12 wire additions = 217 — 1 in `AttentionRulesTests`
  (a short-question notification-body case), 5 in `StoreRulesTests` (`canDeny` vs. a question +
  4 `LinkStateErrorRules` cases), 6 new `HuddleStoreTests` (Mac-only, item 10). Confirmed the
  store tests use fakes only: `FakeFeedSource`/`FakeResponder`/`FakePromptWatcher` are in-memory,
  no `URLSession`/`NSSound`/`UNUserNotificationCenter` anywhere in the file; every `HuddleStore`
  in the new tests is constructed on `AppSettings(suite: AppSettings.throwawaySuite())` (grepped —
  the only `AppSettings(` construction in the file), never `.standard`, so none of them touch the
  owner's real `UserDefaults`, play a sound, or pop a system notification prompt.
- Current state: pushed, CI green, posted `done` to the swarm board
  (`done.wire.174856`). Ready for the PM to merge.
- Next steps: none for this lane; PM merges `harness/20261225-152257-7eb7/wire` at `dcd8f88`.
- Blockers: none.

## 2026-12-25 17:47 — wire lane — step 4: fixed a flaky test found by the first real Mac CI compile
- What changed: dispatched Mac CI (run 51823939321) on `2d160c4` — the first real compile of all
  of wire's App/UI changes plus `HuddleStoreTests`. Build green (`TEST BUILD SUCCEEDED`); Test
  failed exactly one assertion: `testHandleKeyIgnoredForEveryKeyWhileAnAnswerIsSending` saw
  `responder.calls.count == 0`, not `1`. Not a real bug — `respond()` sets `.sending`
  synchronously (what the key-guards correctly rely on, and did pass), but it only actually calls
  `responder.respond(to:with:)` once the `Task` it starts gets scheduled by the cooperative
  thread pool; the test asserted the call count immediately after the four `handleKey` calls with
  no `await` in between, racing that scheduling. Added a 30ms `Task.sleep` before that one
  assertion so the already-started `Task` gets a turn first.
- Current state: `swiftc -parse` clean; `bash Tools/test.sh` 189/189 (Linux, unaffected — this
  bug only showed up on the real Mac XCTest run, never on Linux, since `HuddleStoreTests` doesn't
  compile there). Re-dispatching Mac CI on this fix next.
- Next steps: push, dispatch CI again, confirm green with the matching test count arithmetic
  (base 205 + wire's additions), post `done` on the board.
- Blockers: none.

## 2026-12-25 17:44 — wire lane — step 3: item 10 polish (realSettings helper), verified on Linux
- What changed: polish pass on the `HuddleStoreTests` section PM committed as `e2461e9` (wip,
  unverified) — added a `realSettings()` helper (throwaway `UserDefaults` suite +
  `dashboardURL` set) and switched every test that hands `HuddleStore` a real fake `FeedSource`
  to use it, instead of a bare throwaway-suite settings with no URL. Without a saved URL,
  `resetFeedForCurrentConnection` puts the store in `.demo` regardless of which `feedSource` it
  was given (the empty-URL branch in that function doesn't look at `feedSource` at all) — every
  assertion still happened to hold either way (a successful fetch overwrites `.demo` -> `.live`
  before any assertion ran), but `realSettings()` matches what `AppDelegate.buildServices()`
  actually requires before it builds a real `FeedSource`, so the tests exercise the same
  precondition production code does. All six `HuddleStoreTests` still use only the throwaway
  `UserDefaults` suite (`AppSettings.throwawaySuite()`, a fresh random suite name, never
  `.standard`) — none of them, nor `FakeFeedSource`/`FakeResponder`/`FakePromptWatcher`, touch a
  real network, `NSSound`, `UNUserNotificationCenter`, or the owner's real `UserDefaults`.
- Current state: `swiftc -parse` clean on `StoreRulesTests.swift`. `bash Tools/test.sh` 189/189
  (Linux `HuddleCore` package; the new `HuddleStoreTests` class is inside the `#else` branch and
  only compiles under Xcode on the Mac — this is still its first real compile). `harness verify
  wire` next, then pushing to dispatch Mac CI for the actual build+test of these files.
- Next steps: `harness verify wire`, push, confirm Mac CI green, post `done` on the board.
- Blockers: none.

## 2026-12-25 17:41 — PM (Johnny5), saving lane wire after the budget stop
- What changed: work in progress committed as found, UNVERIFIED: HuddleStoreTests added to StoreRulesTests.swift, never compiled on the Mac.
- Current state: not mergeable.
- Next steps: the lane finishes its brief and runs the gates.
- Blockers: none, the budget is raised.

## 2026-12-25 — lane `prompts` — DONE: CI green, branch pushed
- What changed: nothing further — CI round 2 (run 51824564650, SHA `a594fd0`) came back green:
  `xcodebuild build + test (macOS)` succeeded, `Executed 236 tests, with 0 failures`. Base 205 +
  31 tests this lane added (20 Linux-visible `Core/Answer` tests in `AnswerTests.swift`/
  `PromptTests.swift`, 11 Mac-only: 2 in `AnswerSocketTests` (`NeverCancelsConnection` timeout
  test, `.notSignedIn` sentence test), 9 in the new `PromptWatcherTests` — correcting step 6's
  log, which said 10; it's 9 test functions).
- Current state: branch `harness/20261225-152257-7eb7/prompts` pushed through SHA `a594fd0`.
  `bash Tools/test.sh` 203/203 on Linux throughout; Mac CI green on the final SHA. Full brief
  delivered: `PromptWatcher`'s real socket (attach/follow-events/detach/reconnect/id-mapping),
  `PromptRules`'s real `merging` + wire-prompt decoding, the three `AnswerSocket` fixes
  (`omit_messages`, `maximumMessageSize` 16 MB, timeout-closes-first, `.notSignedIn` sentence),
  `docs/design/answer-path.md`'s attach trace (file:line), and `PromptWatcherTests` covering every
  brief item 7 case plus the item 6 token-leak check.
- Next steps: none for this lane; the PM merges. `wire`'s `PromptWatching` protocol
  (`extension PromptWatcher: PromptWatching {}`) on its own branch was left untouched — this
  lane's `watch(sessionIds:)`/`stop()`/`onChange`/`onProblem` signatures are exactly as the frozen
  contract specifies, so that extension should apply cleanly at merge.
- Blockers: none.

## 2026-12-25 — lane `prompts` — step 7: fix Mac CI actor-isolation errors in PromptWatcherTests
- What changed: `Agent HuddleTests/PromptTests.swift` — first Mac CI round (run 51824440522) failed
  build+test with ~20 `#ActorIsolatedCall` errors: `PromptWatcher` is `@MainActor` (its frozen
  contract), so a plain `async throws` XCTest method is NOT isolated to that actor by default and
  cannot call its init/`watch(sessionIds:)`/`stop()` or mutate `onChange`/`onProblem` directly.
  Fix: annotated `PromptWatcherTests` itself `@MainActor`, isolating every test method to match.
- Current state: `swiftc -parse` clean; `bash Tools/test.sh` 203/203 (unaffected — Linux never
  compiles this Mac-only suite in the first place, so this class of error only surfaces on Mac CI).
- Next steps: push, re-dispatch Mac CI, wait for green on this SHA, then `swarm post ... done`.
- Blockers: none.

## 2026-12-25 — lane `prompts` — step 6: answer-path.md — what attaching itself does (brief item 2)
- What changed: `docs/design/answer-path.md` — new "PromptWatcher: the one socket that reads open
  prompts" section, traced end to end with exact file:line: `session.resume`'s compression
  resolution (`session_controls.py:911-954`), the LOCAL-only policy refresh that never fires for a
  Slack session (`:968-979`), `omit_messages` -> `history=False` at its real call site (`:982`,
  `:990`), `SessionAuthority.attach`'s own side effects (`session_authority.py:452` —
  `session:read` re-check, join as subscriber, cancel a pending close, `reask_on_attach` ->
  `session_deferred_pick.py:42` — only re-presents an ALREADY-PENDING guarded pick, never creates
  one), the reply fields used (`:1019`, `:1024`), the shared event-frame shape
  (`session_events.py:162`), `session.detach`'s exact param set (`:1042`) and why omitting
  `end_reason` matters (`session_authority.py:561-564`), reconnect/refusal/id-mapping behaviour,
  and a "who builds what" + unproven section matching the rest of the document's conventions.
- Current state: `bash Tools/test.sh` 203/203 (doc-only change, no code touched).
- Next steps: `harness verify prompts`, then dispatch Mac CI and wait for it; `swarm post ... done`
  once green.
- Blockers: none.

## 2026-12-25 — lane `prompts` — step 5: PromptWatcherTests (brief item 7, Mac-only)
- What changed: `Agent HuddleTests/PromptTests.swift` — added a second `#if canImport(HuddleCore)
  / #else` block (same pattern as `AnswerTests.swift`'s `AnswerSocketTests`): `FakePromptConnection`
  (scripted `session.resume`/`session.detach` replies keyed by the frame's own rpc id so concurrent
  attaches never cross wires, `pushEvent` for unprompted frames, `simulateServerDrop` vs `close()`
  kept distinct) and `FakePromptTransport`, then `PromptWatcherTests` covering every brief item 7
  case: prompt already open at attach, one arriving later, one settled elsewhere (an unsolicited
  `*.settled` event, as if answered from Slack), two sessions with one refused (the other still
  gets through, no error bubbles), reconnect (a dropped connection gets a fresh one, re-attaches,
  `onProblem` reports then clears), detach without a reason (exact `{session_id,
  subscription_id}` only), and the compression id mapping both ways (an event tagged with the
  gateway's own resolved id still lands under the ASKED id, which is also what the built
  `HuddleRequest.sessionId` carries). Plus item 6: tokens never leak into `onProblem`.
- Current state: `swiftc -parse` clean. `bash Tools/test.sh` 203/203 (Mac-only suite, like
  `AnswerSocketTests`, doesn't build under the Linux `HuddleCore` package — will show once Mac CI
  runs). 10 new Mac-only tests.
- Next steps: `docs/design/answer-path.md` (what attaching itself does, file:line, PromptWatcher
  section), then `harness verify prompts`, then Mac CI dispatch.
- Blockers: none.

## 2026-12-25 — lane `prompts` — step 4: fix askedSessionId(forLive:) in the recovered PromptWatcher
- What changed: `App/Answer/PromptWatcher.swift` (committed as `9f37252` wip after the budget
  stop) — `askedSessionId(forLive:)` had a dead/confused first branch
  (`if watchedSessionIds.contains(liveId), attachments[liveId] == nil { return liveId }`); removed
  it, since `attachments.first { $0.value.liveSessionId == liveId }?.key` alone already covers the
  common uncompressed case too (`outcome.liveSessionId == askedId` then).
- Current state: `swiftc -parse` clean on the file; `bash Tools/test.sh` 203/203 (unchanged —
  `PromptWatcher.swift` is App-layer, outside the Linux-compiled `HuddleCore` package).
- Next steps: `PromptWatcherTests` with scripted `PromptConnection`/`PromptTransport` fakes for
  brief item 7 (open-at-attach, arrives later, settled elsewhere, one session refused doesn't stop
  others, reconnect re-attaches everything, detach never sends end_reason, compression id mapping
  both ways), then `docs/design/answer-path.md` (what attaching itself does, file:line), then
  `harness verify prompts` + Mac CI.
- Blockers: none.

## 2026-12-25 — lane `prompts` — step 3: AnswerSocket fixes (brief item 5)
- What changed: `App/Answer/AnswerSocket.swift` — `URLSessionAnswerTransport.connect` sets
  `task.maximumMessageSize = 16 * 1024 * 1024` (the default 1 MB cap can refuse a wide
  `session.resume` reply or transcript-bearing event outright). `AnswerSocket.awaitReply`'s timeout
  branch now closes the connection BEFORE throwing: `withThrowingTaskGroup` implicitly awaits every
  child, even a cancelled one, and a real `URLSessionWebSocketTask.receive()` can ignore `Task`
  cancellation and simply never return — without the close-first, a stuck `receive()` would hang
  the whole call past its own 10s budget. `AnswerSocketError.BeforeSendReason` gained `.notSignedIn`
  (own sentence: "Sign in to Agent Huddle to send this answer.") — `openConnection` catches
  `SessionControllerError.notSignedIn` (auth lane's frozen case name) separately from any other
  connect failure, which keeps the generic "Couldn't reach Hermes..." for everything else.
  `Agent HuddleTests/AnswerTests.swift`: `FakeAnswerTransport` now holds `[AnswerConnection]`
  (was the concrete fake type) so a second fake shape can share it; new `NeverCancelsConnection`
  (a synchronous `Thread.sleep` receive loop — observes nothing from cooperative `Task`
  cancellation, only `close()`) proves the timeout path actually unblocks; new
  `testTokenProviderNotSignedInGetsItsOwnSentenceNeverTheGenericOne`.
- Current state: `bash Tools/test.sh` 203/203 (Mac-only `AnswerSocketTests` additions are outside
  the Linux-compiled `HuddleCore` package, same as the rest of that suite — `swiftc -parse` clean
  on both touched files). +2 tests will show once CI runs on Mac.
- Next steps: `App/Answer/PromptWatcher.swift`'s real socket (one connection, attach/detach,
  reconnect backoff, compression id-mapping, maximumMessageSize), then
  `docs/design/answer-path.md`.
- Blockers: none.

## 2026-12-25 — lane `prompts` — step 2: PromptRules real merging + wire-prompt decoding
- What changed: `Core/Answer/PromptRules.swift` — `merging(_:prompts:)` now really places prompts
  (brief item 4): the agent carrying a session with a non-empty prompt list gets `requests`
  REPLACED (oldest first, `createdAt` sort) and `state` set from the OLDEST request's kind
  (`.question` -> `.asksQuestion`, else `.needsPermission` — same convention as
  `Core/Store/AnswerOutcome.swift`'s `AnsweredRequestFilter` and `Core/Demo/DemoTeam.swift`, not
  invented here); an agent with no entry, or an empty one, is untouched ("stays as it was") — safe
  because the feed itself always starts a poll with `requests: []` (server lane: the plugin can't
  see them), so there's never a stale list to clear, only ever a fresh one to lay on top (never
  duplicates). New pure `request(from:sessionId:receivedAt:)` (brief item 3): one raw
  `gateway/session_pending_controls.py::register`/`register_clarify` prompt dict -> `HuddleRequest`
  — `command`->`summary`, `description`+`why`+`runs_on` (when present) -> `detail` as readable
  lines, `question`/`multi_select` for clarify, `jobs` OR `edit` -> `hasJobs` (an edit prompt's own
  `choices` is already `['once','deny']` server-side, but it still can't be judged from one command
  line, so it's folded into the same frozen-`HuddleRequest` seam `AllowDenyRules.canAllow` already
  reads — no new field), unknown/missing `kind` -> `.unknown`. `sessionId` on the built request is
  always the id the app ASKED to watch, never a compressed reply's own (kept separately). New
  `resumeOutcome(result:askedSessionId:receivedAt:)` for `PromptWatcher`'s own `session.resume`
  reply: the live `session_id`+`subscription_id` it must key its later `session.detach` on, plus
  the prompts already open at attach.
- Current state: `bash Tools/test.sh` 203/203 (was 184). `Agent HuddleTests/PromptTests.swift`:
  19 new tests (sessionIds, merging x6, request() x8, resumeOutcome x3). Note for whoever reads
  real wire JSON: a JSON integer decodes via `JSONSerialization` as `NSNumber` (bridges to both
  `Int`/`Double`), so `asDouble` reads either — a plain Swift `Int` literal does NOT bridge to
  `Double` via a bare `as?`, which is what the `created_at` fixture caught.
- Next steps: `PromptWatcher`'s real socket (one connection, attach/detach, reconnect backoff,
  compression id-mapping), then the remaining `AnswerSocket` fixes (maximumMessageSize, timeout
  closes-first, notSignedIn sentence), then `docs/design/answer-path.md`.
- Blockers: none.

## 2026-12-25 — lane `prompts` — step 1: session.resume omit_messages, session.detach frame
- What changed: `Core/Answer/AnswerFrames.swift`: `sessionResume` now sends `omit_messages: true`
  (brief item 5 — today's handshake downloaded the whole transcript on every attach,
  `gateway/session_controls.py:977-978` read-only cited in the doc comment); new pure
  `sessionDetach(sessionId:subscriptionId:rpcId:)` for `PromptWatcher`'s upcoming detach, params
  exactly `{session_id, subscription_id}` and NEVER `end_reason` (`session_controls.py:1042-1049`:
  an end_reason present is what turns a detach into closing the session for every other viewer).
  `Agent HuddleTests/AnswerTests.swift`: extended the resume-shape test for `omit_messages`, added
  `testSessionDetachShapeNeverCarriesAnEndReason`.
- Current state: `bash Tools/test.sh` 184/184 (was 183). Next: `PromptRules`'s real
  `merging`/prompt-decoding, then `PromptWatcher`'s real socket, then the rest of the `AnswerSocket`
  fixes (maximumMessageSize, timeout-closes-first, notSignedIn sentence).
- Next steps: implement `PromptRules` (prompt-dict -> `HuddleRequest`, `merging`), then
  `PromptWatcher` (one socket, attach/detach, reconnect backoff), then the `AnswerSocket` fixes,
  then `docs/design/answer-path.md`.
- Blockers: none.
## 2026-12-25 21:00 — auth lane (round 3): CI green, brief done
- Mac CI green on `e583df9` (run 51842593198): build + 250 tests (0 failures) + server plugin
  tests + app-launch + snapshots, all steps succeeded. 232 (round-2 final) + 18 round-3
  additions = 250 (item 1: +3 Mac-only `SessionControllerTests`; item 2: +6 both-platform
  `sameOrigin` cases; item 3: +5 both-platform `RedirectPolicy` cases; item 4: net +1 Mac-only
  `LoopbackListenerTests` (renamed one, added one); item 5: +2 Mac-only `LoopbackListenerTests`;
  item 6: +0 (shell comment only); item 7: +1 both-platform `SettingsButtonRules` case).
- All 7 `r3-auth.md` items done: (1) `SessionController.refresh(_:)` checks, after the network
  call returns, whether the session that STARTED the refresh is still the stored one before
  acting (success or `sessionExpired`) — stale completions save/clear/report nothing, return a
  newer token if one exists, and best-effort-revoke orphaned new tokens against the SAME server
  that issued them (captured before the `await`, confirmed by a dedicated test); `signOut()`
  cancels and drops `refreshTask`. (2) `PKCE.sameOrigin` (pure) + `SettingsScreen.saveURL()`:
  a changed origin calls `signOutAction()` first, while the OLD url is still set. (3)
  `RedirectPolicy.mayFollow` requires the same scheme and port too, with one narrow http->https-
  on-loopback exception. (4) `LoopbackListener.handle` checks `state` before `error`; a
  matching-state `error` hit maps to a new `.spoofedError` (one fixed sentence, never URL text).
  (5) the request line is capped at 16 KB and a connection with no line within `lineTimeout`
  (10s, injectable) is dropped. (6) `run-app.sh`'s ad hoc comment/message corrected — it is NOT a
  stable identity across rebuilds. (7) `SettingsButtonRules.Decision` gained an `action` enum;
  `SettingsScreen.buttonAction()` switches on it instead of comparing `title` strings.
- Also fixed, post-CI, before green: 3 test bugs this round's own new tests had (not production
  bugs) — a `logoutCalls` count that forgot `signOut()`'s own pre-existing best-effort revoke
  runs alongside the new orphan-revoke (correctly 2 calls, not 1), and two connection-drop tests
  that relied on `NWConnection.stateUpdateHandler` alone (not reliably prompt without a live
  read/write in flight) — replaced with a `receive`-based close detection, bounded by a parallel
  timeout.
- Nothing needed from a file this lane doesn't own; no cross-lane symbol introduced (board
  contract, queen 17:51:00/18:10:17 — HuddleStore/HuddleRoot/AgentHuddleApp stay closed until
  the integration pass).
- Blockers: none. Posting `done` on the swarm board.

## 2026-12-25 20:53 — auth lane (round 3): fix 3 Mac CI failures (test bugs, not production bugs)
- What changed: Mac CI (`0c62bf5`, run 51842218047) built clean (250 tests) but found 3 test
  bugs, all in test code I wrote this round, not production: (1)
  `testOldRefreshSucceedingAfterSignOutDoesNotSignBackIn` expected exactly one
  `logoutCalls` — forgot `signOut()` ALSO best-effort-revokes the session that was active when
  Johnny signed out (pre-existing behavior), on top of this round's new orphan-tokens revoke —
  correctly 2 calls, not 1; now asserts the count is 2 and the LAST one is the orphaned tokens.
  (2)/(3) `testDropsAConnectionThatSendsMoreThan16KBWithoutANewline` and
  `testDropsAConnectionThatNeverSendsALineWithinTheTimeout` relied on a raw `NWConnection`'s
  `stateUpdateHandler` alone to notice the server closed it — not reliably prompt without a live
  read/write already in flight. Replaced with a shared `waitForConnectionToClose` helper: a fresh
  `receive` call immediately reports completion/an error the moment the peer actually closes,
  raced against a bounded timeout (so a genuine regression fails the test instead of hanging it).
- Current state: `bash Tools/test.sh` → 206 passed, 0 failed (unchanged — Mac-only fixes).
  Re-dispatching Mac CI.
- Blockers: none.

## 2026-12-25 20:48 — auth lane (round 3): item 7 — Decision gets an action enum
- What changed: `SettingsButtonRules.Decision` gained `action: Action` (`.signOut`/`.signIn`),
  decoupled from the display `title`. `SettingsScreen.buttonAction()` now switches on `action`
  instead of comparing `buttonDecision.title` against string literals ("Cancel", "Sign out").
  "Cancel" and "Sign out" both map to `.signOut` (both already call
  `SessionController.signOut()`); "Retry" and "Sign in" both map to `.signIn`.
- Tests: added `action:` to all 8 existing `Decision` assertions; added
  `testButtonDecisionActionGroupsCancelWithSignOutAndRetryWithSignIn` asserting the action
  grouping directly.
- Current state: `bash Tools/test.sh` → 206 passed, 0 failed (was 205, +1).
- Next steps: all 7 `r3-auth.md` items done — `harness verify auth`, Mac CI on the final SHA,
  `done` on the board.
- Blockers: none.

## 2026-12-25 20:43 — auth lane (round 3): item 6 — run-app.sh ad hoc comment was wrong
- What changed: the comment (and the echoed line) used to claim ad hoc signing was "a stable,
  consistent identity across rebuilds" — wrong: an ad hoc signature is derived from the binary's
  own contents, which change with every build, so macOS still treats each ad hoc rebuild as a new
  app and may re-prompt regardless. Corrected the comment and the exact message, per the brief:
  "Signed ad hoc: macOS may ask for Keychain access again after each build."
- Current state: `bash -n Tools/run-app.sh` passes. No test changes (shell script).
- Next steps: `r3-auth.md` item 7.
- Blockers: none.

## 2026-12-25 20:40 — auth lane (round 3): item 5 — cap the request line, drop a stalled connection
- What changed: `LoopbackListener` now caps the buffered request line at 16 KB (a connection that
  never sends a newline past that is dropped, never buffered without bound) and drops any
  connection that sends no request line within `lineTimeout` (10s in production; injectable via
  `init(lineTimeout:)` so a test can use a short one). Added `forgetConnection`/`dropConnection`
  helpers so every exit path (handled, ignored, timed out, capped, listener torn down) cancels
  the per-connection line-timeout work item the same way — nothing is left dangling.
- Tests: `testDropsAConnectionThatSendsMoreThan16KBWithoutANewline` (a raw `NWConnection` sending
  20 KB with no `\n` anywhere — a real HTTP request's own first line always ends in `\r\n` within
  a few dozen bytes, so `URLSession` can't exercise this cap at all; the listener itself still
  serves the real callback afterward), `testDropsAConnectionThatNeverSendsALineWithinTheTimeout`
  (a 0.2s `lineTimeout`, a raw connection that sends nothing, observed via its own
  `stateUpdateHandler` going `.failed`/`.cancelled`).
- Current state: `bash Tools/test.sh` → 205 passed, 0 failed (unchanged — Mac-only).
- Next steps: `r3-auth.md` items 6-7.
- Blockers: none.

## 2026-12-25 20:33 — auth lane (round 3): item 4 — state checked before error, fixed sentence
- What changed: `LoopbackListener.handle` now checks `state` FIRST for every callback, including
  one with an `error` query param — the old order let ANY page that merely hit this port (no
  matching `state` needed at all) end the sign-in and show its own URL text in the app. Added
  `LoopbackError.spoofedError` (the real server never sends `error` to the loopback redirect —
  it answers 400 itself, `routes.py:487` — so a matching-`state` hit with `error` set can only be
  spoofed); `SessionController.message(for:)` maps it to one fixed sentence, never the query
  string's own text. `.provider(String)` is kept only for "missing code" (an internal fixed
  string this app wrote itself, never from the URL).
- Tests (Mac-only, not in the Linux-visible 205): renamed `testProviderErrorEndsSignIn` ->
  `testProviderErrorWithMatchingStateIsAFixedSentenceNeverURLText` (now expects `.spoofedError`),
  added `testErrorParamWithWrongStateDoesNotEndSignIn` (wrong state + `error` set still just gets
  the page, a subsequent correct-state request still succeeds).
- Current state: `bash Tools/test.sh` → 205 passed, 0 failed (unchanged — these are Mac-only).
- Next steps: `r3-auth.md` items 5-7.
- Blockers: none.

## 2026-12-25 20:27 — auth lane (round 3): item 3 — RedirectPolicy requires scheme and port too
- What changed: `RedirectPolicy.mayFollow` now requires the SAME scheme and port, not just host
  — an https -> http redirect on the same host used to be allowed, which would carry the Bearer
  token in clear text. One narrow exception: http -> https on loopback only (a local fake test
  server upgrading mid-test); any other scheme change, or that same upgrade off loopback, is
  blocked.
- Tests: 5 new `RedirectPolicy` cases — blocks https->http same host, blocks a different port
  same host, allows http->https on loopback, blocks http->https off loopback, blocks the reverse
  (https->http) on loopback too (the exception is one direction only).
- Current state: `bash Tools/test.sh` → 205 passed, 0 failed (was 200, +5).
- Next steps: `r3-auth.md` items 4-7.
- Blockers: none.

## 2026-12-25 20:22 — auth lane (round 3): item 2 — a changed origin signs out first
- What changed: `PKCE.sameOrigin(_:_:)` (pure, Core/Auth) compares scheme+host+port only, case-
  insensitive on scheme/host. `SettingsScreen.saveURL()` now calls it against the CURRENTLY saved
  `store.dashboardURL` before overwriting it: a different origin calls `store.signOutAction()`
  FIRST (while the old URL is still set, so the logout targets the OLD server), then saves the
  new URL; same origin with a different path/trailing slash never triggers it. No
  `connectionChanged()` double-call introduced — `signOutAction`/`dashboardURL`'s own setters
  already call it once each.
- Tests: 6 new `sameOrigin` cases (both platforms) — exact match, ignores path/trailing slash,
  requires same host/scheme/port, case-insensitive on scheme/host.
- Current state: `bash Tools/test.sh` → 200 passed, 0 failed (was 194, +6).
- Next steps: `r3-auth.md` items 3-7.
- Blockers: none.

## 2026-12-25 20:15 — auth lane (round 3): item 1 tests added, passing for the right reason
- What changed: added the two tests `r3-auth.md` item 1 named plus a third verifying the PM's
  specific follow-up check ("the revoke goes to the server that issued the tokens"):
  `testOldRefreshSucceedingAfterSignOutDoesNotSignBackIn`,
  `testOldRefreshEndingInSessionExpiredDoesNotClearANewerSession`,
  `testOrphanedRefreshTokensAreRevokedAgainstTheServerThatIssuedThem`. `FakeSessionTransport`'s
  `holdRefreshUntilReleased` (committed earlier, pre-budget-stop) uses a plain
  `withCheckedContinuation`, deliberately NOT `Task.sleep`-based — `SessionController.signOut()`
  cancelling `refreshTask` must NOT interrupt the hold, since the real-world race is "the network
  call already completed/is completing regardless of Swift Task cancellation" (cancellation is
  cooperative; it can't un-send an HTTP request already past a certain point). The third test
  confirms the orphan-revoke's `baseURL` is the one captured BEFORE the `await transport.refresh`
  call (the server that ACTUALLY issued the orphaned tokens), not `settings.dashboardURL`
  re-read later (which may have changed, e.g. to a new URL Johnny just typed) — this was already
  correct in the committed code (the capture point), this test just proves it.
- Current state: Linux `swiftc -parse` passes; `bash Tools/test.sh` → 194 passed, 0 failed
  (unchanged — none of this touches Linux-visible code).
- Next steps: `r3-auth.md` items 2-7.
- Blockers: none.

## 2026-12-25 20:08 — PM (Johnny5), saving lane auth after the daily budget stop
- What changed: work in progress committed as found, UNVERIFIED: r3-auth item 1 only (refresh that ends after a sign-out): SessionController guard plus a held-refresh fake; its two tests are NOT written yet, items 2-7 not started.
- Current state: not mergeable.
- Next steps: the lane finishes its round-3 brief and runs the gates.
- Blockers: none, the daily budget is raised.

## 2026-12-25 19:35 — auth lane (round 2): CI green, brief done
- Mac CI green on `6ff9576` (run 51826259912): build + 232 tests (0 failures) + server plugin
  tests + app-launch + snapshots, all steps succeeded. 205 base + 27 auth additions (24 in
  `AuthTests.swift`: +2 Keychain fake-backed tests replacing the real-Keychain one, +5
  `LoopbackListenerTests` over real loopback sockets, +9 `SessionControllerTests` (forced
  refresh/shared outcome, a failed save, the two PM-correction race tests), +8
  `SettingsButtonRules` pure-function cases; +3 net in `FeedTests.swift`: -1 the old blanket
  "any token error is signedOut" test, +4 split generic-error-vs-SignedOutError-vs-isSignedOut
  coverage) = 232.
- All 8 `r2-auth-full.md` items done: (1) listener accepts multiple connections, ignores
  non-`/callback` requests, a wrong `state` gets the page but doesn't end sign-in; (2) all
  listener state mutation funnels through its own serial queue, a pending outcome survives a
  callback or cancellation arriving before `waitForCallback`; (3) `refreshedAccessToken()` forces
  a refresh but returns an already-newer token without a second network call via
  `lastIssuedAccessToken`; (4) `FeedClient` only maps a `SignedOutError`-conforming token failure
  to `.signedOut`, exposes `isSignedOut`, never conforms the whole enum; (5) Settings binds
  `store.demoMode` directly (no `liveSettings`), never double-calls `connectionChanged`, turns
  demo off on sign-in, derives "Cancel" from `SignInSignal` (not `LinkState.connecting`, per the
  PM's own correction), and "Sign out" survives a failed feed via `SignedInSignal`; (6)
  `KeychainTokenStore` takes an injectable `SecureItemStore`, tests never touch the real
  Keychain, a failed save is a visible sentence; (7) `run-app.sh` codesigns (real identity, else
  ad hoc) and never fails the run; (8) `URLSessionAuthTransport` is ephemeral with a cross-host
  redirect guard.
- Also fixed, post-CI, before green: a real race the PM's own correction exposed in testing —
  `expectedState` used to only be set inside `waitForCallback`, so a callback arriving before
  that call (even the legitimate one) was wrongly treated as a state mismatch; moved it to
  `bind(expectedState:)` instead, closing the gap rather than narrowing it.
- Deviations: `SettingsButtonRules` (new pure decision function) lives in `Core/Auth/PKCE.swift`
  rather than a new file (team rule: no new `.swift` files — helpers go inside owned files).
  `LoopbackListening`'s protocol signature changed (`bind(expectedState:)`/
  `waitForCallback(timeout:)` instead of `bind()`/`waitForCallback(expectedState:timeout:)`) —
  this lane's own internal protocol, no other lane calls it, not one of the frozen signatures.
- Unproven: real-browser, real-dashboard, real-Keychain end-to-end sign-in (by design — CI/tests
  never touch the real Keychain, a real browser, or the live dashboard); only simulated via fakes
  and real loopback sockets.
- Nothing needed from a file this lane doesn't own.
- Blockers: none. Posting `done` on the swarm board.

## 2026-12-25 19:25 — auth lane (round 2): fix real LoopbackListener race CI caught + a test bug
- What changed: Mac CI (`0883c7c`) build succeeded but found a REAL bug: `expectedState` was
  only ever set inside `waitForCallback`, so a callback that arrived (even the legitimate one)
  before `waitForCallback` was called got compared against the default `""` and wrongly treated
  as a state mismatch — it was never completed, and `waitForCallback` then had nothing to
  consume but the timeout. Fixed by moving `expectedState` to `bind(expectedState:)` (the caller
  already knows the state before binding — `SessionController.signIn()` generates it before
  `makeListener()`/`bind()` — so this closes the gap entirely, not just narrows it); dropped the
  now-redundant parameter from `waitForCallback(timeout:)`. `LoopbackListening`/`FakeLoopbackListener`/
  all `LoopbackListenerTests` call sites updated to match (purely this lane's own internal
  protocol — no cross-lane signature affected). Also fixed a genuinely wrong test assertion
  (`testStaleAttemptSucceedingLateDoesNotOverrideANewerLiveOne`): it checked
  `exchangeCalls.last?.code`, but the stale attempt's own (already in-flight) network call
  obviously still gets recorded when it resumes — added `FakeTokenStore.saveCount` and asserted
  THAT doesn't move instead, which is what the fix actually guarantees.
- Current state: `bash Tools/test.sh` → 194 passed, 0 failed (unchanged — none of this touches
  code the Linux package sees). Re-dispatching Mac CI.
- Blockers: none.

## 2026-12-25 19:12 — auth lane (round 2): fix Mac CI compile error #2 (async let capture)
- What changed: Mac CI (`2f0a9f2`) build-for-testing failed: `testProviderErrorEndsSignIn`
  (`LoopbackListenerTests`) passed an `async let` binding through the `XCTAssertThrowsErrorAsync`
  helper's `@autoclosure` parameter — "capturing 'async let' variables is not supported". Inlined
  a plain `do`/`catch` instead (no closure involved).
- Current state: `bash Tools/test.sh` → 194 passed, 0 failed (unchanged — Linux never compiles
  this Mac-only test file body at all). Re-dispatching Mac CI.
- Blockers: none.

## 2026-12-25 19:05 — auth lane (round 2): fix Mac CI compile errors (not caught by Linux parse)
- What changed: Mac CI (`14256ac7`, `ca29a18`) failed to BUILD — 5 errors Linux `swiftc -parse`
  can't catch (it only checks syntax, not types): `Result<String, Error>` uses the existential
  `any Error`, so `.failure(.timedOut)`/`.failure(.cancelled)`/`.failure(.provider(...))` in
  `LoopbackListener.swift` can't infer `LoopbackError` — fully qualified now
  (`.failure(LoopbackError.timedOut)` etc., 4 call sites). `URLSessionAuthTransport.init`'s
  default argument `Self.makeSession()` is also illegal (`Self` can't appear in a default
  argument expression) — changed to `URLSessionAuthTransport.makeSession()`.
- Current state: `bash Tools/test.sh` → 194 passed, 0 failed (unchanged — these were pure
  type-checking errors Linux can't see at all). Re-dispatching Mac CI.
- Blockers: none.

## 2026-12-25 18:35 — auth lane (round 2): PM correction — SignInSignal + generation guard
- What changed: fixed a bug the PM caught (swarm board queen 17:51:00) before CI: `isSigningIn`
  had been reading `LinkState.connecting` directly, but that state also covers the first load
  after launch, a dashboard URL save, and the demo switch — a slow first load with a valid
  session showed "Cancel", and pressing it ran `signOut()` and cleared a perfectly good session.
  Fix: `SessionController` gets a new in-process `SignInSignal.isRunning`, true ONLY while its
  own `signIn()` is actually executing; `SettingsScreen`'s button decision now goes through a new
  pure `Core/Auth.SettingsButtonRules.decision(linkState:isSigningIn:signedInSignalActive:)`
  (Linux-testable) fed by `SignInSignal.isRunning` and the existing `SignedInSignal.isActive` —
  no new `HuddleStore` symbol, per the board contract. Also added `signInGeneration` (bumped by
  every `signIn()` and by `signOut()`): a cancelled/superseded `signIn()` call now checks it
  before touching `listener`, `SignInSignal`, `SignedInSignal` or `onStateChange` at every
  post-`await` point (including BEFORE `tokenStore.save` — a stale attempt's own session must
  never silently overwrite a newer one's), so it can never clobber a newer attempt or an
  explicit sign-out that started meanwhile.
- Tests: 8 new `SettingsButtonRules` cases (both platforms) — first load with/without a session,
  sign-in running, sign-in failed, feed failed while signed in, signed out, live/stale, demo.
  2 new `SessionControllerTests` (Mac-only, using a `FakeLoopbackListener` enhanced with
  `holdUntilReleased`/`release()` to hold one `signIn()` call open while a second runs
  concurrently): a stale attempt succeeding late doesn't override a newer `.live`, and doesn't
  re-save its own session over the newer one's; a cancelled earlier attempt doesn't report
  `.signedOut` over a newer attempt that's still legitimately running.
- Current state: `bash Tools/test.sh` → 194 passed, 0 failed (up from 186: +8 new, all
  Linux-visible — the 2 new Mac-only `SessionControllerTests` don't compile here).
- Next steps: Mac CI on the final SHA (re-dispatching — the earlier dispatch was on code this
  fix has since changed).
- Blockers: none.

## 2026-12-25 18:18 — auth lane (round 2): run-app.sh signing (item 7)
- What changed: `Tools/run-app.sh` now codesigns the build it just produced — Johnny's own
  "Apple Development" identity (from `security find-identity -v -p codesigning`) when one is
  installed, else ad hoc (`codesign --sign -`) — and prints which one in one line. Never fails
  the run: both signing attempts are `if` conditions (`set -e` doesn't fire inside one), so a
  `codesign` failure just falls through to "continuing unsigned". CI is untouched — it still
  builds with `CODE_SIGNING_ALLOWED=NO` and never calls this script.
- Current state: `bash -n Tools/run-app.sh` passes. All 8 brief items now addressed in this
  lane's files; next is the Mac build/test gate (`harness verify auth`) and CI.
- Blockers: none.

## 2026-12-25 18:12 — auth lane (round 2): Settings rewrite (item 5)
- What changed: `SettingsScreen.swift` — demo switch now binds `$store.demoMode` directly (that
  contract landed in round 1's core merge, confirmed present in this worktree); `liveSettings`
  and the local `showDemoTeam`/`onAppear` sync are gone. Neither `saveURL()` nor the demo toggle
  calls `connectionChanged()` itself any more — `store.dashboardURL`/`store.demoMode`'s own
  setters already do (board contract, queen 15:23:23). Starting a real sign-in while "Show demo
  team" is on now turns the switch off first. `isSigningIn` reads `store.linkState == .connecting`
  (durable, survives Settings being torn down and rebuilt) instead of a local `@State
  signInTask`; "Cancel" and "Sign out" both now just call `store.signOutAction()` —
  `SessionController.signOut()` already calls `listener?.stop()`, which is exactly "cancel" for a
  sign-in still in flight, and the running attempt lives in `SessionController` (held by the app
  delegate for the app's lifetime), never in this view's state. `isSignedIn` now falls back to
  `SignedInSignal.isActive` for `.failed` (added to `SessionController.swift` earlier this run),
  so a feed hiccup after a real sign-in still offers "Sign out" instead of "Retry"/"Sign in".
- Current state: Linux `swiftc -parse` passes (SwiftUI/AppKit files don't type-check on Linux —
  per `AGENTS.md` this is the best available pre-CI check for this half). `bash Tools/test.sh`
  unaffected (186 passed, 0 failed — this file isn't in the Linux `HuddleCore` package).
- Still to do: `Tools/run-app.sh` signing (item 7), then the Mac build/test gate and CI.
- Blockers: none.

## 2026-12-25 18:02 — auth lane (round 2): Keychain fake + FeedClient outage/signed-out split
- What changed: `KeychainTokenStore` now takes an injectable `SecureItemStore` seam (real
  `SecItemStore` in production); `KeychainTokenStoreTests` goes through a new
  `FakeSecureItemStore` and never touches the real Keychain again (item 6). `lastSaveFailed`
  (via `FallibleTokenSave`, added to `SessionController.swift` earlier this run) now reflects a
  real `SecItemAdd`/`SecItemUpdate` failure. `FeedClient.fetchAttempt`'s token-provider catch now
  only maps to `.signedOut` for an error conforming to `Core/Store`'s `SignedOutError` (item 4);
  everything else (a 503/network error while `refreshedAccessToken()` forces a refresh) maps to
  `.networkError`. Added `FeedClientError.isSignedOut` (not a blanket `SignedOutError`
  conformance on the whole enum — board contract, queen 15:23:21); `wire` matches `.signedOut`
  directly until the merge.
- Tests: `AuthTests.swift` — `LoopbackListenerTests` (NEW, real loopback sockets, items 1/2):
  ignores a non-`/callback` request then serves the real one, a wrong `state` doesn't end
  sign-in, `stop()` before `waitForCallback` still ends it, a callback that fully completes
  before `waitForCallback` is called is not lost, a provider `error` ends sign-in.
  `SessionControllerTests` — forced-refresh (item 3, 4 new tests), a failed save reports
  `.failed` not `.live` (item 6), `SignedInSignal` tracks sign-in/out and survives an outage
  (item 5). `FeedTests.swift` — renamed/split the old blanket "any token error is signedOut"
  test into generic-error-is-networkError + `SignedOutError`-conforming-is-signedOut, same for
  the retry path, plus `isSignedOut` coverage.
- Current state: `bash Tools/test.sh` → 186 passed, 0 failed (Linux-visible subset: PKCE +
  Core/Store + Core/Feed; the Mac-only `App/Auth`/`UI/Settings` suites above don't compile here
  and will only run on Mac CI).
- Still to do: `SettingsScreen.swift` (item 5's remaining pieces), `run-app.sh` signing (item 7),
  then Mac CI.
- Blockers: none.

## 2026-12-25 17:55 — auth lane (round 2), resuming after the budget stop
- What changed: `SessionController.swift` rewritten to match the already-committed
  `LoopbackListener.swift` (the two had drifted after the budget stop). Items 2/3/4/5/6/8 of
  `r2-auth-full.md`: `refreshedAccessToken()` now forces a refresh (bypassing the local
  `isExpired` check) but returns the already-current token without a second network call when
  `tokenStore`'s session has moved on since `lastIssuedAccessToken` was read (item 3).
  `URLSessionAuthTransport` uses an ephemeral `URLSession` and a redirect delegate that blocks a
  cross-host hop via the feed lane's own `RedirectPolicy` (item 8). `signOut()`/the Cancel path
  now clear a new in-process `SignedInSignal.isActive` flag (item 5, see below) and
  `lastIssuedAccessToken`. A failed `tokenStore.save` (checked via a new `FallibleTokenSave`
  protocol — `TokenStore.save` itself returns `Void`, frozen, can't signal failure) now reports a
  plain sentence instead of silently claiming `.live` (item 6); `KeychainTokenStore` itself isn't
  updated to conform yet — next step.
- Still to do (this file only, from `r2-auth-full.md`): `KeychainTokenStore` (inject a
  `SecureItemStore` seam, conform to `FallibleTokenSave`, update `AuthTests`' Keychain test to
  use a fake), `FeedClient.isSignedOut` + outage-vs-signed-out reclassification, `SettingsScreen`
  (`store.demoMode` binding, drop `liveSettings`, no double `connectionChanged()`, Cancel via
  `store.signOutAction()`, Sign-out still offered on a failed feed via `SignedInSignal`),
  `run-app.sh` codesigning, new tests for all of the above, then `harness verify auth` + Mac CI.
- Current state: Linux `swiftc -parse` passes on this file; `Tools/test.sh` not yet run (other
  owned files still mid-rewrite). Not mergeable yet.
- Blockers: none.

## 2026-12-25 17:41 — PM (Johnny5), saving lane auth after the budget stop
- What changed: work in progress committed as found, UNVERIFIED: LoopbackListener.swift rewritten, never compiled; SessionController and everything else still the old version.
## 2026-12-25 20:22 — look lane, PM review #2 verified: CI green, vision-checked, board corrected
- What changed: no code this entry — verification only. `harness verify look` (test gate green,
  206 tests). Posted the corrected board contract (`contract.look.201437`): `wrapThreshold` is
  gone, replaced by `charactersPerLine: Int = 40`; name and first two params unchanged; the
  `HuddleStore.allow(_:)` guard the PM/wire add at merge is unaffected. Mac CI dispatched on
  final SHA `dc22258` (run 51841993195): **success** — build, **228 tests** (217 prior + 11: 10
  for the word-wrap simulation rule, 1 for the `very-long` detail test), 42 server, app launch,
  15 snapshots. Downloaded the artifact and vision-checked `long`/`very-long`/`permission`/`queue`:
  - `long.png`: full 8-line command visible, no ellipsis, **no "Show all" control at all**,
    Allow **bright lime and active**, key hints include `↩ Allow`. Exactly the PM's expected
    outcome — the old `wrapThreshold` false-block is gone.
  - `very-long.png`: description shows all 7 lines (`Why:`/`Runs on:` both fully visible, no
    scrollbar needed at this height) — proves item 2. Command still truncates after step 5
    ("…"), "Show all" present, Allow dim/disabled with the "Show all to Allow" hint, Deny/In
    Slack active, key hints omit `↩ Allow`. Exactly the PM's expected "stays blocked" outcome.
  - `permission.png`/`queue.png` (both Idea Scout, short commands): unaffected regression-wise —
    command fully visible, Allow active/bright lime, queue's "1 of 3" + switch hints intact.
- Current state: all 3 PM review #2 items (word-wrap estimate, description no-cut, `.id()`
  identity check) landed, tested, and verified against CI + vision. Item 3 required no code
  change (already correct, documented in place).
- Next steps: none for this lane; `HuddleStore.allow(_:)`'s guard (contract `contract.look.201437`)
  is wire/PM's to add at the merge, same as before.
- Blockers: none.

## 2026-12-25 20:17 — look lane, PM review #2 items 1b/1c/2/3 wired (all 3 items done)
- What changed: `PermissionCard.swift`:
  - `CommandBlock`: non-expanded branch now applies `.lineLimit` ONLY when `commandIsLong` is
    true; when it's false, the text gets no line limit at all (item 1, "make a hidden cut
    impossible").
  - New `DescriptionBlock` replaces the plain `Text(description).lineLimit(2)` — no line limit
    ever, scrolls past 6 lines instead of silently cutting `Why:`/`Runs on:` (item 2; `prompts`
    puts multi-line detail there for a real tool call).
  - Item 3 (verified, NOT changed): `RequestCard.swift:28`'s `.id(request.id)` on the `Group`
    wrapping `PermissionCard` already resets `commandExpanded` correctly when he switches via
    the queue's arrow keys — standard SwiftUI `.id()` contract (changing it discards the whole
    subtree's `@State`, including `PermissionCard`'s own). Documented at the `@State` site
    itself with the exact line reference; left as-is. `commandExpanded` stays the single place
    this state lives in `look`'s code (PM moves it into `HuddleStore` at the merge).
  - `DemoTeam.swift`: `veryLongRequest`'s `detail` is now 7 lines (`Why:`/`Runs on:`/`Owner:`/
    `Retries:`/`Logs:`/`Notify:`), past `DescriptionBlock`'s 6-line threshold, so the
    `very-long` snapshot also proves the description fix.
  - 2 new `DemoTeamTests` assertions (detail line count/content). `bash Tools/test.sh`: 206
    passed (was 205, +1).
- Current state: all three PM review #2 items landed and unit-tested. The board contract
  `contract.look.175942` still names the removed `wrapThreshold` param and needs correcting.
- Next steps: correct the board contract, run harness verify + Mac CI on the final SHA, download
  the fresh snapshots and vision-check `long`/`very-long`/`permission`/`queue`, `done` on the
  board.
- Blockers: none.

## 2026-12-25 20:13 — look lane, PM review #2 item 1a: real word-wrap simulation (RED→GREEN)
- What changed: `RequestRules.swift` replaces the old `wrapThreshold` (110 chars, a 3-line-era
  heuristic) with `estimatedWrappedLineCount(_:charactersPerLine:)` — a real greedy word-wrap
  simulation (pack whole words per line, character-level fallback only for one oversized word),
  at `commandCharactersPerLine = 40` (measured off `long.png`'s widest rendered line, ~41 chars,
  rounded down to err towards blocking). `commandIsLong`/`allowBlockedByUnseenCommand`/
  `allowBlockedHintText` all route through it now (same function, same constant, as PM review
  asked). `allowBlockedByUnseenCommand` keeps its name; `wrapThreshold` is gone, replaced by
  `charactersPerLine` — first two params (`_ text:, expanded:`) unchanged. Tests written RED
  first (confirmed compile failure against the removed `wrapThreshold` test calls), then green:
  `bash Tools/test.sh` 205 passed (was 195, +10 — includes a word-wrap-never-undercounts proof
  against the real measured `long` command, the 6 PM-specified cases: 300-char one-liner,
  10/11 estimated lines, few-real-lines-that-wrap-past-10, one oversized word, empty text).
- Current state: the rule itself is fixed and tested. Not yet wired: `CommandBlock` still applies
  `.lineLimit` unconditionally in its collapsed branch (needs to apply NONE when `commandIsLong`
  is false); item 2 (description `.lineLimit(2)` can still hide `Why:`/`Runs on:`); item 3
  (confirm `.id(request.id)` in `RequestCard` actually resets `PermissionCard`'s `commandExpanded`)
  not yet checked/documented. Board contract `contract.look.175942` still names the old
  `wrapThreshold` param and needs correcting.
- Next steps: fix `CommandBlock`'s lineLimit gating, item 2 (description scroll, `very-long` demo
  gets `Why:`/`Runs on:` lines), item 3 (verify + document, no code change expected), correct the
  board contract, re-run the verify/CI/vision loop.
- Blockers: none.

## 2026-12-25 18:25 — look lane, PM follow-up verified: CI green, vision-checked
- What changed: no code this entry — verification only. `harness verify look` (test gate green,
  195 tests; `build` still the expected non-Mac known-failure). Mac CI dispatched on final SHA
  `3c30bf4` (run 51826171544): **success** — build, **217 tests** (210 prior + 7: 6 for the
  Allow-safety rule/key-hints param, 1 for `very-long`), 42 server, app launch, 15 snapshots
  (correction: the 2026-12-25 17:53 report said 15, the artifact actually had 14 then — PM
  caught it; it's genuinely 15 again now that `very-long.png` was added). Downloaded the
  artifact and vision-checked `list`/`team`/`long`/`very-long`:
  - `list.png`: the bar now stops at the same right edge on every row (~x604 in the capture),
    clearly short of the icon column (~x617+) — including the failed/idle rows, where the X no
    longer touches or crowds the bar (confirmed ~14px clear gap). Item 1 fixed.
  - `team.png`: title + reserved icon space looks right, nothing cut off early (titles here are
    short — "PM"/"Dev · Render" — so this doesn't stress-test a long title, but the bar/icon gap
    matches `list.png`'s). Item 2 fixed.
  - `long.png`: full command renders with no "…" cutoff; "Show all" is still offered (the
    command is still "long" by `commandIsLong`'s char-length rule even though nothing is visibly
    truncated at the new 10-line collapse — a deliberately conservative reading of the safety
    rule, see below); Allow is dim/disabled with the "Show all to Allow" hint, Deny/In Slack
    stay bright and active, key hints show only "D Deny"/"Esc Close".
  - `very-long.png`: the 14-line command visibly truncates ("…" after step 5); same Allow-
    disabled/hint/Deny-active pattern as `long.png`, now actually exercising real truncation
    (not just the length heuristic).
- Current state: PM follow-up review done — all 3 items landed, tested, verified against CI and
  vision. One design note worth flagging: `allowBlockedByUnseenCommand` reuses `commandIsLong`'s
  existing combined rule (char-length OR line-count), so `long.png` blocks Allow even though its
  (now fully visible) text isn't actually cut off — a conservative/safe choice ("if the card
  would ever offer Show all, don't trust Allow before it's pressed"), not a bug.
- Next steps: none for this lane; the merge-time `HuddleStore.allow(_:)` guard (board contract
  `contract.look.175942`) is wire/PM's to add.
- Blockers: none.

## 2026-12-25 18:17 — look lane, PM follow-up review done (all 3 items wired)
- What changed:
  1. `GroupRow.swift`/`TeamScreen.swift`: new shared `rowIconColumnWidth = 18` (one stacked
     22pt icon minus its 4pt offset-bleed), replacing the old `44` (sized for two side-by-side
     icons pre-item-3). Applied to the title line's trailing padding AND, newly, to the
     progress bar (`RowProgressBar`) too — the bar now stops before the icon column on both
     screens, matching frame 6, and no longer runs under the X on the short failed/idle rows.
  2. (same commit) — the 44pt-too-much fix above.
  3. `PermissionCard.swift`: `CommandBlock`'s `expanded` is lifted from local `@State` to a
     `@Binding` owned by `PermissionCard`; its default collapse raised 3→10 lines. Allow is now
     `.disabled(sending || RequestRules.allowBlockedByUnseenCommand(request.summary, expanded:))`
     with a hint line ("Show all to Allow") when blocked; Deny/In Slack untouched.
     `permissionKeyHints` gained `allowBlocked` to drop the misleading `↩ Allow` hint while
     blocked. New pure rule `RequestRules.allowBlockedByUnseenCommand`/`allowBlockedHintText`
     (Core/Rules, tested RED first — confirmed compile failure, then green). New demo variant
     `very-long` (14-line command, `DemoTeam.swift`) + snapshot, so the Allow-blocked state is
     actually exercised, not just the length-only `long` case. `showsAllowButton`/
     `showsDenyButton` signatures unchanged (board contract). Posted the new rule's exact
     signature + the `HuddleStore.allow(_:)` guard wire/PM must add at merge as a board contract
     (board post `contract.look.175942`).
  - `bash Tools/test.sh`: 195 passed (was 188 before this review, +7: 6 for the new rule/key-hint
    param, +1 for `very-long`).
- Current state: all three follow-up items coded and unit-tested. Not yet run: `harness verify
  look`, Mac CI, or the vision re-check of `list`/`team`/`long`/`very-long`.
- Next steps: run the verify/CI loop, download the fresh snapshots, vision-check them against
  `sheet.jpg` frame 6 and the new safety behaviour, fix anything that still differs, `done` on
  the board. Report must say 14 snapshots (the earlier report said 15 by mistake), now 15 again
  with `very-long` added.
- Blockers: none.

## 2026-12-25 18:10 — look lane, PM follow-up review: Allow-safety pure rule (RED→GREEN)
- What changed: `Core/Rules/RequestRules.swift` adds `allowBlockedByUnseenCommand(_:expanded:collapsedLines:wrapThreshold:)`
  and `allowBlockedHintText(...)` (PM review: "a long command is cut after 3 lines while Allow is
  active and Return approves it, so he could approve a part he has not seen" — Allow must block
  until "Show all" on a long, still-collapsed command). `permissionKeyHints` gained an
  `allowBlocked` parameter (no other lane calls it) so the `↩ Allow` hint disappears while
  blocked. `showsAllowButton`/`showsDenyButton` untouched (board contract). Tests written RED
  first (confirmed compile failure), then green: `bash Tools/test.sh` 194 passed (was 188, +6).
- Current state: pure rule done and tested. Not yet wired into `PermissionCard`/`CommandBlock`
  (view side: lift `expanded` out of `CommandBlock` into `PermissionCard`, disable Allow +
  show the hint) or the list-row bar/icon-column fixes (items 1/2 of this follow-up).
- Next steps: wire the view side, bump `CommandBlock`'s default collapsed lines 3→10, add the
  `rowIconColumnWidth` shared constant + bar trailing padding in `GroupRow`/`TeamScreen`, new
  snapshot for an 11+ line command, post the `allowBlockedByUnseenCommand` signature + the exact
  `HuddleStore.allow(_:)` guard as a board contract, run the full verify/CI/visual-check loop.
- Blockers: none.

## 2026-12-25 18:05 — look lane, CI green + snapshot-vs-video verification (brief done)
- What changed: no code this entry — verification only. `harness verify look` (test gate green,
  188 tests; `build`/`server` not runnable on this Linux host, documented known failure).
  Dispatched Mac CI via `workflow_dispatch` on SHA `6b52766`: run 51824149248, **success** —
  Build ✓, Test **210 passed** (183 repo baseline + my 7 test-file changes net +5, matching
  `bash Tools/test.sh`'s own 188 = 183+5 on Core alone), Server plugin 42 passed, App launch ✓,
  Snapshots ✓ (all 15 PNGs incl. `permission-sent.png`). Downloaded the snapshot artifact and ran
  `vision_analyze` against all 15, cross-checked against `docs/reference/sheet.jpg` frames 6-10:
  - **list/question/permission/queue/link-failed/team/team-request/detail/permission-detail**: colours
    now blue/pink/orange/purple on rows 1-4 (item 6); count sits right after the title, icons
    reserved at line-end (item 2); arrow stacked above X (item 3); asking member's name sits
    between the row and its card (item 3); `N/M label` line sits above a full-width bar on its
    own line, matching frame 6 exactly (item 4); permission card is on Idea Scout with a fitting
    command (item 7, `permission.png`/`permission-detail.png`/`queue.png` all confirm); question
    card is the video's verbatim HOOK text (item 7, `question.png`/`team-request.png`); Team
    screen's PM row reads "PM", no longer repeats the header's project title (item 9,
    `team.png`/`team-request.png`); detail screen's checklist is frame 7's six steps verbatim,
    terminal command agrees with the running step (item 5, `detail.png`).
  - **permission-sent.png**: confirms the item-1 fix end-to-end — Idea Scout's row is collapsed
    (no inline card) with its status line reading "Allowed ✓" in lime, exactly frame 9.
  - **question.png**: disabled Send now reads as a plain neutral/grey pill (legible), not
    olive-on-olive; key hints and the 1/2/3 option badges are visibly brighter (item 8).
  - **Left for a later pass (not in this brief's 11 items, found while comparing)**: on the
    `failed`/`idle` demo rows only (`Release notes`, `Docs cleanup` — no video row shows these
    states), the stacked arrow/X icons now sit only ~5-7px above the full-width status bar
    because those short cards have no `N/M label` line to push the bar down — a visible crowding,
    not a pixel overlap, introduced by stacking the icons vertically (item 3) on cards that are
    shorter than the four video rows. `Show all`/`Copy` on a long command card, and the per-card
    member-count digit having no pill background, are PRE-EXISTING MIT-ported styling choices,
    not in brief scope, flagged only for awareness.
- Current state: all 11 round-2 look brief items (`r2-look-full.md`) implemented and verified:
  1 (permission-sent snapshot), 2 (count placement), 3 (icon stack + asker name), 4 (progress bar
  placement), 5 (checklist/terminal agreement), 6 (video colours), 7 (permission/question demo
  fit + verbatim text), 8 (contrast), 9 (PM title), 11 (RequestRules signatures untouched, already
  correct). CI green on final SHA `6b52766` (run 51824149248): 210 tests (base 205 + my 5 new).
- Next steps: none for this lane; the one cosmetic nit above (failed/idle row icon/bar spacing)
  is worth a follow-up ticket but isn't a brief item.
- Blockers: none.

## 2026-12-25 17:48 — look lane, round-2 brief items 1/5/6/7/9 + tests
- What changed: `App/SnapshotRunner.swift` adds the `permission-sent` snapshot (frame 9: mutates
  the store between the two existing layout passes so `onChange(initial:true)`'s fix is actually
  exercised, not just assumed). `Core/Demo/DemoTeam.swift`: Polish · Watch Videos' checklist is
  now frame 7's six steps verbatim (was five, mismatched) and its terminal command now agrees
  with the running step (`01-hook.mp4`, was `03-huddle.mp4`); the permission demo moved to Idea
  Scout (frame 8) with a command that fits it; the question demo uses the video's verbatim HOOK
  text; the four video-row PM ids are tuned so avatars land on blue/pink/orange/purple; PM title
  is `"PM"` (was the project title, duplicating the team header). `Agent HuddleTests/DemoTeamTests.swift`
  updated/added 7 tests for all of the above (5 net new). `bash Tools/test.sh`: 188 passed, 0
  failed (183 baseline + 5 new).
- Current state: round-2 look brief items 1-9, 11 addressed in code (items 2/3/4/8 landed in the
  prior `a2ab3aa` commit: GroupRow/TeamScreen row layout + icon stacking, Components.swift
  ProgressRow restack (checked against frame 6 again — matches: label line above a full-width
  bar), PillButton/KeyHints contrast). Not yet run: `harness verify look`, Mac CI, or the
  snapshot-vs-video visual compare.
- Next steps: run `harness verify look`, push for Mac CI, download the fresh PNG snapshots and
  compare each against its video frame with vision_analyze, fix whatever still differs, then
  `swarm post … done`.
- Blockers: none.

## 2026-12-25 17:41 — PM (Johnny5), saving lane look after the budget stop
- What changed: work in progress committed as found, UNVERIFIED: Components, GroupRow, TeamScreen, QuestionCard edited, untested; DemoTeam and SnapshotRunner not started.
## 2026-12-25 23:05 — server lane round 5 item 6: README rewritten to ~10 lines, confirms terminal:null
- What changed: round 4's README section (allowlist tables, what to add) is fully obsolete now
  that round 5 deletes the mechanism it described; replaced with a ~10-line round 5 section
  (`command_label`/`output_label`/`_step_label`, how to add a program, what's left). Round 3's
  section trimmed to its still-true part (`redact()` pattern extensions, attack.py 0/84) with a
  pointer to `handoff.md` for the deleted withhold-mechanism history. Fixed round 2's stale
  "Fail closed" bullet in place (claimed `build_terminal`/`build_steps` "no longer depend on
  pattern-masking" — now neither depends on Hermes AT ALL, a stronger and different claim).
  Confirmed item 6b: `docs/design/feed-contract.md` already types `terminal: TerminalSnapshot?`
  (nullable) with a `"terminal": null` example in its own sample payload — no change needed.
- Current state: `bash Tools/test-server.sh` 115/115 green, docs match the code.
- Next steps: `harness verify server`, CI on the final SHA, real-box counts confirmed, `done`.
- Blockers: none.

## 2026-12-25 22:40 — server lane round 5 items 1-5: constant labels, no copied text
- What changed: PM's 3rd attack (attack3.py) found secrets still passing as ARGUMENTS of an
  allowed command (18/38) and in the OUTPUT of allowed tools — round 4's allowlist gate still
  COPIED the recognized command/output text through once a gate passed, and any gate built from
  rules (not a fixed enumeration) always has a shape nobody excluded. The PM ends the filtering:
  the feed no longer copies ANY character of a command or its output. This round mostly deletes
  code: both allowlists, the segment-rule functions, `hide_tool_text`, `HIDDEN_LINE`/
  `OUTPUT_HIDDEN`, their tests and stats are gone. `redact()`, `_free_text_should_wipe`, and
  `_final_document_scrub` stay (unchanged).
  - **Item 1**: `command_label(raw) -> Optional[str]` — recognizes a known command shape and
    returns ONLY a constant string from a fixed table (git subcommands, swift/swiftc/xcodebuild,
    dotnet/npm family/npx subcommands, pytest/ffmpeg/ffprobe, harness subcommands, 3 exact
    `bash Tools/*.sh` names) — never a piece of the input, recognized or not. Splitting (on `&&`,
    single `&`, `||`, `|`, `|&`, `;`, `#`, `\r`, a real or literal `\n` — per the user's own
    correction, "good enough to pick a constant", not a real shell parser) only decides WHICH
    table entry matched; an unrecognized piece (a leading `cd`, a secret standing in for a
    program name, a path-disguised program, an env assignment, …) is silently skipped, its own
    content never examined beyond "does it match a known shape". For a chain, the label is the
    first RECOGNIZED piece (per the user's own correction) — not "a leading cd, then the very
    next piece" as originally drafted.
  - **Item 2**: `output_label(label, raw_output)` — `""` unless `label` is one of a fixed set of
    test/build/render labels AND a known result pattern is found in the raw output; then a line
    built ONLY from that pattern's own (<=5 digit) integers, in this module's own words
    (`"N passed, M failed"`, `"Build succeeded"`/`"Build failed"`, `"rendering frame N/M"`).
  - **Item 3**: `_step_label` — terminal reuses `command_label`; read/edit show a base name only
    when its extension is on a fixed list (swift/py/ts/tsx/js/html/css/scss/md/json/yml/cs/kt/xml/
    sh/txt/glsl/plist/png/jpg/mp4) and it passes the present per-line rule, else `"Read a file"`/
    `"Edit a file"`; search is always `"Search the code"` (no argument inspection at all now);
    web is `"Search the web"`/`"Read a page"` by tool, never a host; everything else is a fixed
    phrase per kind (`"Delegate a task"`/`"Call a tool"`). Nothing here depends on Hermes
    anymore — every result is a table constant/fixed phrase/allowed-extension base name, so
    `build_terminal`/`build_steps` no longer gate on `redactor_available()` at all (verified:
    identical results with Hermes blocked, new test added).
  - **Item 4**: unchanged (kept per the brief).
  - **Item 5**: `stats` now carries `commands_total`/`commands_labelled` only (the old
    line/shown-block counters are gone with the mechanism they measured).
  - Property test added (`test_property_*`, 3 tests): for commands/outputs/step arguments with
    random words mixed in, every string in `terminal`/`steps` is built only from table constants,
    a fixed phrase, <=5-digit numbers, or an allowed file name.
  - 60+ new/updated tests; net test count 104 (was 132 — this round deletes far more tests than
    it adds, matching "this round mostly deletes code").
- Current state: `bash Tools/test-server.sh` 115/115 green (with AND without Hermes — verified
  both before pushing). `attack.py` 0/84 both interpreters. `attack2.py`/`attack3.py` seeds
  41-45: 0 for EVERY line in both files (command/output/"output after build (info)"/cut output/
  step/attack3's 4 categories), all attack2 controls "ok". Real `/opt/data`: 6 groups ~0.11s,
  commands 10 labelled / 35 unlabelled of 45, Hermes re-scan of the full feed JSON unchanged.
- Next steps: item 6 (README, <=10 lines), contract confirmation (item 6b), then the full Done
  checklist (harness verify, CI, board).
- Blockers: none.

## 2026-12-25 21:50 — server lane round 4 items 1-5: allowlist, not denylist
- What changed: PM's own 2nd attack (attack2.py) found 25-29/67 new shapes still leaking through
  round 3's per-line DENYLIST for terminal/steps. The rule is turned around:
  - **Item 1 (command allowlist)**: `command_is_harmless`/`build_command_display` — `shlex`
    (punctuation-aware) splits a raw command into segments at `&&`/`||`/`;`/`|`/newline (real or
    literal `\n`); EVERY segment's own program must be on a short allowlist (git subcommands,
    ls/pwd/mkdir/swift/swiftc/xcodebuild, dotnet/npm/pnpm/yarn/npx subcommands, node/python3 with
    a script file never `-c`/`-e`, bash with a `Tools/` script, pytest/harness/ffmpeg/ffprobe,
    bare `cd`), none may contain `$(`/backtick/`<`/`>`/`<<` (checked on the RAW segment text, not
    rejoined tokens — `shlex`'s own punctuation tokens lose that adjacency), none may be an env
    assignment, and (except git/mkdir/ls) none may carry a short `-p -P -a -w -N -u -U` flag
    (glued or not). Otherwise only the first segment's own program name is shown, and only when
    it is itself a plain word, does not ALSO trip the present per-line rule, AND the command had
    more than that one bare token (a single-token "command" IS the secret, not a name + hidden
    args — this was the one real gap PM's "command" surface still had after the first pass: 7/67
    single-token fakes like a bare dropbox/slack/square/mapbox/ssh-key/jwt-shaped token leaked as
    their own "program name"). A shown command still passes the present per-line rule underneath
    (defense in depth, not a replacement).
  - **Item 2 (output allowlist)**: `output_is_allowed`/`build_output_display` — output is shown
    only after a SHOWN command whose own program is on a SECOND, smaller list (same minus
    `git diff`/`show`/`log`, and minus node/python3/cd entirely — nothing that can print a file's
    own contents). Otherwise the whole output collapses to one line, `OUTPUT_HIDDEN`. A result
    line whose JSON did not parse (the log writer cut it) never shows output either way.
  - **Item 3 (steps)**: `_step_label` per kind — terminal reuses rule 1; read/edit show the
    file's own base name only (never shown unless it looks like `name.ext` and passes the
    per-line rule); search shows a base name too but ONLY from the text after the first comma —
    the pattern itself is never shown, matched or not; web shows the URL's host only; everything
    else (agent/other) shows its verb, no argument ever.
  - **Item 4 (free text whole-wipe)**: `redact()` gained an optional `replacement` parameter and a
    new first check, `_free_text_should_wipe` — an opaque run, a known vendor prefix, or a
    password tool WITH ARGUMENTS (requires non-whitespace text after the match; a bare mention
    with nothing after it is an ordinary sentence and is untouched) replaces the WHOLE text with
    `replacement` (the caller's own role/state word: PM title -> "PM", a progress/status label ->
    "working", a task title -> its own role). An ordinary sentence with none of these three shapes
    still goes through the existing per-pattern masking exactly as before.
  - **Item 5**: `stats` gained `commands_total`/`commands_shown`, `output_blocks_total`/
    `output_blocks_shown` (one count per whole command/output block, not per line, matching the
    brief's own phrasing) alongside the existing per-line `steps_total`/`steps_hidden`.
  - Per the user's own correction: every "0 leaks" test added is paired with its OWN positive
    control proving the SAME function still shows real, harmless content through a REAL
    `-> terminal(...)`/`-> read_file(...)` log line (not a bare string) — otherwise hiding
    everything unconditionally would also pass "0 leaks" and prove nothing. 38 new tests; no
    patterns added for individual tool names (per the brief's own instruction) — the allowlist
    and the three structural item-4 triggers are the only new surface.
- Current state: `bash Tools/test-server.sh` 132/132 green (both with Hermes importable and
  blocked). `attack.py` unaffected: 0/84 leaking. `attack2.py` seeds 11-15: 0 leaks for command,
  output, cut output and step; every one of the six control commands "shown". Real `/opt/data`:
  6 groups ~0.14s; commands 9 shown/34 hidden of 43; output blocks 2 shown/41 hidden of 43; steps
  129 shown/388 hidden of 517; Hermes re-scan of the full feed JSON unchanged.
  NOT chased (explicitly outside the brief's own Done line, and would mean "patterns for single
  shapes" for item 4, which the brief forbids): `attack2.py`'s "output after build (info)" path
  (29/67, an ALLOWED-output command whose own text still trips the present per-line rule — a
  defense-in-depth gap, not an allowlist gap) and "free text" path (38/67, mostly new
  password-CLI tool NAMES the round-3 `_PASSWORD_TOOL_RE` does not recognize).
- Next steps: item 6 (README), then the full Done checklist (harness verify, CI, board).
- Blockers: none.

## 2026-12-25 22:05 — server lane round 4 item 6: README documents the allowlists
- What changed: added a "Round 4" README section: the allowlists themselves (and how to add a
  program to either one), the per-kind step rules, the free-text whole-wipe rule, and the counts.
  Corrected round 3's own "ONLY this mechanism" claim in place (a denylist has the same losing
  race a masking allowlist does — round 4's own 2nd attack proved it) rather than leaving it to
  silently contradict round 4. Stated plainly what is left, per the brief's own instruction: a
  build/test tool on the output allowlist whose own stdout holds a secret shape the present
  per-line rule does not recognize, and a free-text sentence naming a password tool outside
  `_PASSWORD_TOOL_RE`'s fixed list — both acknowledged gaps in the per-line safety net, not a
  false claim about the allowlist gate.
- Current state: `bash Tools/test-server.sh` 132/132 green, docs match the code.
- Next steps: `harness verify server`, CI on the final SHA, `done` on the board.
- Blockers: none.

## 2026-12-25 22:20 — server lane round 4, Mac CI found 8 new tests assumed Hermes everywhere
- What changed: Mac CI (run 51846942030) failed 8 of the new round-4 tests because the Mac
  runner has no `/opt/hermes` — the EXACT mistake made (and fixed) earlier in round 3, repeated
  for the brand-new tests this round added. Added `force_redactor` to all 8 (the positive
  controls for command/step/read/web, the cut-result-JSON test, 2 step-label tests, 1 new-fixture
  output test). Verified BOTH with Hermes importable and with it import-blocked (local Mac-CI
  simulation) before pushing this time, not just assumed.
- Current state: `bash Tools/test-server.sh` 132/132 green both ways.
- Next steps: re-dispatch Mac CI on the new SHA and wait for green, then `done` on the board.
- Blockers: none.

## 2026-12-25 21:05 — server lane round 3 items 3-7: fail-closed, working_since, titles, order
- What changed:
  - **Item 3**: `_reduced_free_text(state, percent)` — without the real Hermes redactor, a task's
    title/status line reduce to state words + percent (not the goal/progress text itself); a PM's
    status line does the same. Progress `label` is nulled (percent/completed/total stay).
  - **Item 4 (real bug fix)**: `pm_state_and_working_since` no longer uses `last_activity_at` for
    `working_since` when no delegation is running — that value moves on every step, so a row
    Johnny crossed off mentally kept coming back. It now uses the session's own LATEST `user`
    message timestamp (the start of the current turn), read by `pm_progress` from the same
    `messages` scan it already does, stable across every assistant/tool row until a genuinely new
    user message arrives. The running-delegation branch is untouched (already used the earliest
    dispatch, immune to a second delegation in the same turn).
  - **Item 5 (real bug)**: multiple active Slack threads in one project/channel each produced
    their own PM row, all titled identically "<project> PM". New `_dedupe_pm_titles_in_group`:
    the single newest PM (by `updated_at`) keeps a bare "PM" (the group header already names the
    project — round 2's "<project> PM" repeated it, which was itself the bug); every other PM
    row gets its own session title (already redacted), cut to 40 characters, or "PM · <n>" when
    it has none (or when Hermes is unavailable — no free text trusted there either). `pm_title()`
    is kept only as a harmless no-op shim for any external caller of the old name.
  - **Item 6 (real bug)**: `project_title_for_channel` now prettifies a registry `## ` header
    that is ITSELF just a lowercase slug ("## agent-huddle" -> "Agent Huddle"); a header that
    already has real casing is left verbatim. `channel_name_fallback`/`read_slack_channel_sessions`
    strip a chat name's own leading "#" (real data had one).
  - **Item 7**: groups now return in `_group_sort_key` order — any group with a `working` agent
    first, then newest activity, ties by id — so the list never visibly reshuffles between polls
    of the same real state.
  - 17 new tests (unit-level for `pm_state_and_working_since`/`pm_progress`/
    `_dedupe_pm_titles_in_group`/`_group_sort_key`/`channel_name_fallback`, plus a fail-closed
    free-text test and two registry-prettify tests); 3 existing tests updated for the new bare
    "PM" title and the prettified-slug title.
- Current state: `bash Tools/test-server.sh` 103/103 green. `attack.py` still 84 cases, leaking: 0,
  over-redacted: [] (unaffected, different surface). Both with Hermes importable and blocked.
- Next steps: real-box run (counts, timing, hidden/shown line counts), docs, `harness verify
  server`, CI, `done`.
- Blockers: none.

## 2026-12-25 21:15 — server lane round 3, README corrected to describe withholding
- What changed: `Server/huddle/README.md` gained a "Round 3" section explaining item 1's
  withhold-not-mask mechanism for tool-call content, and the real bugs items 4-7 fixed
  (`working_since` drift, duplicate PM titles, slug group titles, group order). The round-2
  "Fail closed" and "Titles" bullets, which no longer describe reality, are corrected in place to
  point at round 3 instead of silently contradicting it (the brief's own "Done" requirement: the
  README must describe withholding, not claim complete pattern coverage).
- Current state: `bash Tools/test-server.sh` 103/103 green, docs match the code.
- Next steps: the real `/opt/data` read-only run (counts, timing, hidden/shown line counts),
  `harness verify server`, CI, `done` on the board.
- Blockers: none.

## 2026-12-25 21:25 — server lane round 3, real-box run found a real bug: hash-slug channels
- What changed: the real-box run (`test_build_feed_real_opt_data`) showed a group literally
  titled "#brainstorming" — item 6's channel-name "#" strip only touched `chat_name` fallbacks,
  not the ROOT CAUSE: registry.md's own channel-index line for a "no project" channel is
  sometimes just `C0X \u2192 #brainstorming (executive, no project)` — the registry's OWN slug
  carries the "#", so both the group id and (since `_prettify_slug` can't un-capitalize a "#")
  its title kept it. Fixed at the source: `_parse_registry_channel_map` strips a leading "#" off
  the slug the moment it is parsed, so neither the id nor the prettified title ever carries one.
  Also added `stats` dict wiring to the real-data test, reporting the brief's own "how many
  terminal lines/steps are hidden" counts (never content).
- Current state (real `/opt/data`, this run): 6 groups (Agent Huddle, Anybodygottalight,
  Mixemergency Api, Brainstorming, Scratchvision Mobile, Legendsonly) in ~0.22s; terminal lines
  21 hidden of 92 total; steps 48 hidden of 493 total; Hermes re-scan of the full feed JSON:
  unchanged. `bash Tools/test-server.sh` 104/104 green. `attack.py` unaffected: 0/84 leaking,
  over-redacted: [].
- Next steps: `harness verify server`, CI on the final SHA, `done` on the board, report per item.
- Blockers: none.

## 2026-12-25 21:35 — server lane round 3, Mac CI found 2 tests assuming Hermes everywhere
- What changed: Mac CI (run 51844290230) failed two existing e2e tests
  (`test_build_feed_end_to_end`, `test_build_feed_older_finished_batch_drops_but_keeps_still_running`)
  because the Mac runner has no `/opt/hermes` — item 3's new fail-closed free-text reduction
  correctly kicked in there, so task titles came back as `"idle 40%"`/`"working"` instead of the
  real `"server"`/`"beta"`/`"gamma"` the tests expected. Both tests predate the `force_redactor`
  fixture (round 2) and never adopted it; added it to both, same as every other structural test
  that checks real title/label content rather than Hermes' own redaction.
- Current state: `bash Tools/test-server.sh` 104/104 green, verified BOTH with Hermes importable
  (this box) and with it import-blocked (local Mac-CI simulation) before pushing, not just
  assumed this time.
- Next steps: re-dispatch Mac CI on the new SHA and wait for green, then `done` on the board.
- Blockers: none.

## 2026-12-25 20:35 — server lane round 3 item 2: redact() class coverage — attack.py 0/84
- What changed: `redact()` now runs `_CLI_FLAG_SECRET_RE`/`_BARE_KV_SECRET` BEFORE Hermes (its own
  env-assignment pass stops at the first whitespace, so a QUOTED value containing a space —
  `password="P@ss w0rd!..."`, `--password "value with space"` — came back only partially masked
  if Hermes saw it first; checked directly). New dedicated patterns for every shape `attack.py`
  found: sshpass (both quoting styles), mysql/mysqldump/psql glued `-p` (with a negative
  lookbehind fix — the bare `-p` was matching the SECOND `-p` inside `--password` itself,
  replacing the flag and leaving the real value after the space untouched), lftp's comma-password,
  htpasswd's trailing arg, a CLI long-flag pattern (`--password VALUE`, space form), a SAS/Azure
  `sig=` query param, a Slack webhook URL, a "the password is X" sentence form, an XML sensitive
  element, and JSON `code`/`code_verifier`. `_BARE_KV_SECRET`'s/`_JSON_KV_SECRET`'s keyword sets
  now use bare `pass` (subsuming password/passwd/passphrase/anypass as a word or name part, per
  the brief's own phrasing) instead of listing each form. Every vendor prefix in `_SECRET_PATTERNS`
  dropped its minimum body length to 4+ (was 10-30+) so a CUT-OFF prefix (a log tail stopping
  mid-token) still gets fully redacted; added `shpat_`/`SG.`/`ya29.`/`dop_v1_`/`gitlab_`/`glpat-`/
  `sk-proj-`/`rk_live_`/`xapp-`/`npm_`/`hf_`, missing before. 16 new regression tests (own
  concatenation-built fakes, distinct from `attack.py`'s own seed/values) lock in every class.
- Current state: `attack.py` — **84 cases, leaking: 0; over-redacted: []** — with BOTH
  `/opt/hermes/.venv/bin/python3` and the project's own venv interpreter. `bash Tools/test-server.sh`
  91/91 green, both with Hermes importable and with it import-blocked (Mac-CI simulation).
- Next steps: items 3-7 (fail-closed free text, working_since drift, PM title dedup, slug
  prettify, group ordering), then the real-box counts, docs, gates, CI, `done`.
- Blockers: none.

## 2026-12-25 20:10 — server lane round 3 item 1: withhold, don't mask, for tool-call content
- What changed: PM's own `attack.py` run (18/84 leaking: sshpass, mysql -p, lftp, htpasswd, curl
  glued -u, cut vendor prefixes, SAS sig, Slack webhook, "password is X" sentences, XML, JSON
  `code`, quoted values with spaces) proved pattern-masking cannot be the primary defense for
  arbitrary tool output. New `hide_tool_text(text) -> (result, total_lines, hidden_lines)`:
  decides per RAW line, before any cut, whether it could hold a secret — `redact()`/Hermes
  changes it, a sensitive word anywhere (even inside a longer name: pass/pwd/secret/token/
  credential/api key/access key/private key/auth/cookie/bearer/signature/sig=/code_verifier/
  webhook), a password-taking CLI (sshpass/htpasswd/lftp/mysql+family/curl+wget -u/--user incl.
  glued/openssl/docker login/security/ftp), a known vendor prefix even cut off, or an opaque
  20+ char run mixing letters+digits (allowing 40-char hex/UUIDs/short path segments) — and
  replaces the WHOLE line with `HIDDEN_LINE`, never a partial mask. A private-key block hides
  every line from BEGIN through END or to end-of-text; a line that opens a sensitive key with no
  value yet also hides the next line. `build_terminal`/`build_steps` now use this (NOT `redact()`
  patterns) for command/output/step-argument content — pattern masking there is REPLACED, not
  supplemented, per the brief. Both gained an optional `stats` dict param (never part of the feed
  contract) that tallies `terminal_lines_total/hidden` and `steps_total/hidden`, threaded through
  `build_agent_from_task`/`build_feed`, for the brief's own "how many are hidden" ask.
  New tests send every attack.py SHAPE class (built fresh here, different seed/values) through
  `build_terminal` as command AND output, and through `build_steps` as a step argument, asserting
  no 6-char slice of the fake secret survives anywhere — proving item 1 directly (attack.py itself
  only exercises `redact()`, never this surface).
- Current state: `bash Tools/test-server.sh` 75/75 green, both with Hermes importable and with it
  blocked. `attack.py` still 18/84 leaking (expected: it calls `redact()` only — item 2, next).
- Next steps: item 2 (extend `redact()`'s own patterns with the leaked shapes) to get `attack.py`
  to 0, then items 3-7.
- Blockers: none.

## 2026-12-25 17:55 — server lane round 2, fixing gap 1/2 of the budget-stop list
- What changed: `feed_core.redact()` now runs this module's own vendor-prefixed/opaque token
  patterns (`ghp_`, `ghs_`/`gho_`/`ghu_`/`ghr_`, `github_pat_`, `AIza`, `sk-`, `sk_live_`, `AKIA`,
  JWT, `xox*`, `Bearer`/`Basic`, `Pwd=...;`, credential URLs) FIRST and ALWAYS, fully replacing the
  whole match — Hermes' own `redact_sensitive_text` masks these with a partial head/tail reveal
  ("ghp_ab...klmn") that leaks real secret-BODY characters beyond the public vendor prefix, which
  the brief's hard gate (now confirmed directly by Johnny) treats as a leak. Added
  `_BARE_KV_SECRET` (a bare `key=value`/`password=value` match anywhere in the text — Hermes' own
  lowercase env-assignment pass only fires at a line start or after an underscore-joined prefix,
  so "db password=x connect" slipped through; proven by running the real import directly, not
  assumed) and `_URL_CREDENTIALS`, both applied unconditionally on top of Hermes. Rewrote the
  `test_build_terminal_redacts_and_caps_output` assertion to check the real secret body is absent
  (not the literal substring `"ghp_"`, which a partial-reveal mask can legitimately still contain).
- Current state: `bash Tools/test-server.sh` 50/51 (one known failure: `test_build_feed_end_to_end`
  needs the `sessions` fixture schema extended for the new columns — next commit).
- Next steps: fixture schema, then tests for items 3-8, then docs, then the real-data run.
- Blockers: none.

## 2026-12-25 18:05 — server lane round 2, sessions fixture schema (gap 3)
- What changed: `_make_state_db`'s `sessions` fixture table extended with the columns round-2 code
  actually reads (`source`, `parent_session_id`, `model_config`, `end_reason`, `chat_id`,
  `chat_type`, `origin_json`); a keyword-friendly `_session(...)` helper replaces bare positional
  tuples at call sites. `test_build_feed_end_to_end` now also asserts the PM row's title
  (`pm_title(group title)`, never the raw session `display_name`) and `session_id` (set on the PM,
  null on every member row).
- Current state: `bash Tools/test-server.sh` 51/51 green again.
- Next steps: tests for items 3-8 (finished-agent step states, PM working/done/idle +
  working_since, PM-without-delegation groups, batch pruning), then docs, then the real-data run.
- Blockers: none.

## 2026-12-25 18:20 — server lane round 2, tests for items 3-8
- What changed: new tests covering every remaining brief item: `test_build_steps_last_step_state_matches_agent_state`
  (item 3, done/failed/idle finish the checklist correctly, only "working" still shows "running");
  `pm_state_and_working_since` tests (item 4: a running delegation or recent activity means
  working, a stale PROGRESS line alone does not, done/idle split on last percent==100);
  `compression_lineage_root`/`pm_session_id` tests (item 6: walks a real continuation chain,
  stops at a branch/delegate fork, degrades on a missing row/older schema, null for every
  non-Slack source); `pm_title` (item 7); `read_slack_channel_sessions` (item 5: filters
  `source == "slack"` + `chat_type == "group"` + the 24h window) plus a full
  `build_feed` end-to-end proving a PM-only group appears for a session that never delegated; and
  a `build_feed` end-to-end for item 8 proving an older FINISHED delegation batch's member drops
  while a still-RUNNING older-batch member and the newest batch both survive (the "still running"
  member uses its own freshly-timestamped log, not the shared fixture log, so the proof is really
  about the batch rule and not a staleness coincidence).
- Current state: `bash Tools/test-server.sh` 64/64 green.
- Next steps: README/MEMORY docs for round 2, then the real `/opt/data` read-only run (counts,
  timing, group titles, before/after Hermes redactor comparison), then the gates.
- Blockers: none.

## 2026-12-25 18:35 — server lane round 2, docs
- What changed: `Server/huddle/README.md` gained a "Round 2" section documenting the layered
  redaction order (own private-key/vendor-token full-strip → Hermes' real redactor → own bare
  key=value/URL-credential patterns, fail-closed when Hermes is unimportable) and the true-state/
  session-id/PM-without-subagents/title/batch-pruning rules. `docs/design/feed-contract.md`'s
  `session_id` field gained one clarifying line: it resolves to the compression-lineage root
  `session.resume` actually accepts, not necessarily the dispatching session's raw id. `MEMORY.md`
  gained one architecture-decision bullet on the redaction layering (the prior entry's "feed's
  redaction misses JSON-style secrets" is now resolved and explained).
- Current state: `bash Tools/test-server.sh` 64/64 green, docs match the code.
- Next steps: the real `/opt/data` read-only run (counts, timing, group titles, before/after
  Hermes redactor comparison over the full JSON — no log/feed content pasted anywhere), then
  `harness verify server`, then CI.
- Blockers: none.

## 2026-12-25 19:05 — server lane round 2, the real "Done" scan found a real gap, now closed
- What changed: the brief's own acceptance check ("run Hermes' redactor over the complete feed
  JSON; it must change nothing") FAILED the first time against this box's real, live data — a
  developer agent's `terminal.output` (real content, never logged or pasted anywhere) changed
  under a direct `redact_sensitive_text(force=True)` re-scan even though it had already been
  through `feed_core.redact()` (which itself already calls Hermes). Proven NOT a per-call
  non-determinism issue (two back-to-back `_HERMES_REDACT` calls on the same fixed string always
  agree, and a value it already changed once is stable under a second call) — it is specifically
  that going through `redact()` once, mid-pipeline, on real data can still miss something a later,
  independent call on the SAME resulting string catches. `redact()` now loops Hermes' pass to a
  fixed point (bounded at 4 iterations) instead of calling it once. `build_feed()` additionally
  runs a brand-new `_final_document_scrub`: a last pass over EVERY string leaf of the assembled
  feed dict, blanking (`"[redacted]"`) any leaf Hermes' redactor still wants to change on a direct
  re-scan, rather than ever returning it — this is what actually makes the brief's "Done" bar true
  for real, independent of the underlying cause. Verified 4/4 consecutive real runs: "unchanged".
  Two new fixture tests cover `_final_document_scrub` directly (blanks a flagged leaf, leaves
  clean siblings and non-string leaves untouched; no-ops when Hermes is unavailable).
- Current state: `bash Tools/test-server.sh` 66/66 green. Real `/opt/data` run: 6 groups
  (scratchvision-mobile, legendsonly, agent-huddle, mixemergency-api, anybodygottalight,
  #brainstorming) in ~0.14s; Hermes re-scan of the full JSON: unchanged (4/4 runs). No log/feed
  content pasted here or anywhere else.
- Next steps: `harness verify server`, then dispatch Mac CI on this branch and wait for green.
- Blockers: none.

## 2026-12-25 19:10 — server lane, reverting an out-of-footprint edit
- What changed: `harness verify server` flagged `docs/design/feed-contract.md` as OUT OF
  FOOTPRINT (this lane owns only `Server/huddle/` + `Tools/test-server.sh` + `handoff.md` +
  `MEMORY.md`) — a prior commit's clarifying line on `session_id` touched that file by mistake.
  Reverted it to the pre-round-2 version with `git checkout 7774197 -- docs/design/feed-contract.md`;
  the same clarification is already in `Server/huddle/README.md`'s round-2 section, which this
  lane does own.
- Current state: `bash Tools/test-server.sh` 66/66 green, unchanged by this revert (docs-only).
- Next steps: `harness verify server` again, then CI.
- Blockers: none.

## 2026-12-25 19:25 — server lane round 2, CI found a real portability gap, now closed
- What changed: Mac CI (run 51825925485) failed `Server plugin tests` — the Mac runner has no
  `/opt/hermes` at all (this plugin's real deployment target is the VPS, which always does), so
  `redactor_available()` correctly reported False there (fail-closed working as designed), but
  five tests had assumed Hermes is always importable and broke: (1) `test_redact_json_secret_...`
  genuinely needed a fix, not just the test — this module's own patterns had no JSON-quoted-key
  coverage at all (`"password": "..."`/escaped-JSON-in-JSON), relying entirely on Hermes for one
  of the brief's own explicit hard-gate cases; added `_JSON_KV_SECRET`, applied ALWAYS and FIRST,
  independent of Hermes. (2) Four structural tests (`build_steps`/`build_terminal` label/shape
  assertions) don't test Hermes' own redaction content, so they now use a new `force_redactor`
  fixture (a pass-through stand-in for `_HERMES_REDACT`) to stay host-independent; this module's
  own always-on patterns still run underneath it. (3)
  `test_redactor_available_reflects_real_import` is now conditional on `/opt/hermes` actually
  existing on the current host, asserting True on the VPS and False elsewhere, instead of assuming
  one host everywhere.
- Current state: `bash Tools/test-server.sh` 66/66 green BOTH with Hermes importable (normal, this
  box) and with it deliberately blocked (simulating the Mac runner) — verified both paths directly,
  not assumed. `bash Tools/test.sh` (Swift core, under `flock`) 183/183. `harness verify server`:
  only the expected `build` NOT RUN (platform darwin required, this host is linux).
- Next steps: re-dispatch Mac CI on the new SHA and wait for green.
- Blockers: none.

## 2026-12-25 17:41 — PM (Johnny5), saving lane server after the budget stop
- What changed: work in progress committed as found, UNVERIFIED: feed_core.py redaction, states, session ids and batch pruning written; 2 redaction tests FAIL, fixture lacks new sessions columns, items 3-8 untested.
- Current state: not mergeable.
- Next steps: the lane finishes its brief and runs the gates.
- Blockers: none, the budget is raised.

## 2026-12-25 15:40 — wire lane — step 2: real services, prompts wiring, remaining defects (1,2,4,5,6,7,9)
- What changed (`briefs/r2-wire-full.md`): `App/AgentHuddleApp.swift`'s `buildServices()` now
  returns `(FeedSource?, RequestResponder?, PromptWatching?)` and builds the REAL
  `AnswerSocket(baseURL:tokenProvider:)` (item 1 — was the never-sending no-arg stub),
  `FeedClient(refreshedTokenProvider: sessionController.refreshedAccessToken, tokenProvider:
  sessionController.validAccessToken)`, and one `PromptWatcher(baseURL:tokenProvider:)` per
  connection (item 2). `App/HuddleStore.swift`: new `PromptWatching` protocol +
  `extension PromptWatcher: PromptWatching {}` (a structural seam onto the prompts lane's frozen
  concrete class, same trick as `SessionControllerError: SignedOutError`, so a fake can stand in
  for tests without touching that lane's file); `configure`/`init` take a `promptWatcher` param;
  `attachPromptWatcher` stops the old one and wires `onChange` (re-merges `PromptRules.merging`
  over the CURRENTLY DISPLAYED feed through the same `applyMergedFeed` pipeline a poll uses, so a
  prompt shows at once and — because the next poll's merge diffs against that same already-merged
  `feed` — never fires `onNewRequest` twice) and `onProblem` (new `@Published promptProblem`,
  item 2's one visible line that never hides the list). `applyNewFeed`/`applyMergedFeed` split:
  the poll path merges prompts BEFORE `FeedDiff` and calls `promptWatcher.watch(sessionIds:
  PromptRules.sessionIds(in:))` after every feed (item 2); the shared tail (defect-4 filtering,
  diff, per-item callbacks) now also fires a new `onPollEvents(newRequestCount:finishedAgentCount:)`
  exactly once per call (item 6 — a sound decision must happen once per poll, not once per event).
  `poll()`'s catch now calls `LinkStateErrorRules.isSignedOut` (step 1's new pure function,
  item 3) and skips the `.signedOut` overwrite while `linkState == .connecting` (item 4: a poll
  racing a sign-in attempt must not stomp `.connecting`). `respond`'s `.alreadyResolved` branch
  now calls a new `applyAlreadyAnsweredOutcome` — shown 2s then removed like a sent answer, its id
  remembered the same way (item 5: it used to sit on the card forever, uncleared).
  `App/Shell/Notifier.swift`: first notification waited for the real `requestAuthorization`
  grant before posting (step 1 shipped the 80-char/ellipsis half of item 7; this is the race
  half). `UI/HuddleRoot.swift`: removed the per-event `Sound.playAttention()` calls from
  `AppDelegate.showAttention`/`handleFinished`, replaced with one `store.onPollEvents` closure
  using `AttentionRules.soundToPlay` + `Sound.playAttention()`/`playFinished()` (item 6 — a
  finished agent used to incorrectly replay the "needs you" sound via `handleFinished`, never
  `playFinished()`); added `promptProblemLine` (item 2's visible line) and scroll-position-aware
  fade (`ScrollBottomKey` preference, item 9 — the fade used to show even once Johnny had
  scrolled all the way to the bottom, since it only ever checked total content height).
- Current state: `bash Tools/test.sh` 189/189 (unchanged this commit — these are App/UI files,
  Mac-only, not part of the Linux `HuddleCore` package; `swiftc -parse` clean on all four touched
  files: `HuddleStore.swift`, `AgentHuddleApp.swift`, `HuddleRoot.swift`, `Notifier.swift`).
  `bash Tools/test-server.sh` unaffected (3/3, not re-run this commit — no server file touched).
  Item 10 (Mac-only `HuddleStore` tests with fakes) is next, then CI.
- Next steps: add Mac-only `HuddleStoreTests` (fakes for `FeedSource`/`RequestResponder`/
  `PromptWatching`) to `StoreRulesTests.swift`, re-run Linux gates, push, dispatch Mac CI.
- Blockers: none.

## 2026-12-25 15:33 — wire lane — step 1: AllowDenyRules/LinkStateErrorRules/notification truncation
- What changed (items 3, 7, 8 of `briefs/r2-wire-full.md`): `Core/Store/AnswerOutcome.swift`'s
  `AllowDenyRules.canAllow`/`canDeny` now delegate to `RequestRules.showsAllowButton`/
  `showsDenyButton` (requests lane's frozen signatures) instead of keeping their own copy —
  `canDeny`'s copy was missing the `kind == .permission` check, so the `D` key could deny a
  QUESTION whose `choices` happened to include the literal string `"deny"` (item 8).
  `Core/Store/PollingRules.swift`: new `LinkStateErrorRules.isSignedOut(_:)` — `is
  SignedOutError` alone never matched a feed error (`FeedClientError` deliberately doesn't
  conform, per that file's own doc comment), so this matches `FeedClientError.signedOut`
  directly too (board contract: until lane `auth` lands `FeedClientError.isSignedOut`). Not yet
  wired into `HuddleStore.poll()` — next commit. `Core/Rules/AttentionRules.swift`:
  `notificationBody` now caps a QUESTION's text at 80 characters too (it used to show in full,
  unbounded) and cut text always ends with "…" (item 7) — renamed `truncatedCommand` to
  `truncated` since it now applies to both branches (no other file called the old name).
  `App/Shell/Notifier.swift`'s "ask after grant" half of item 7 is still open — next commit.
  Tests: `AttentionRulesTests.swift` rewritten for the new truncation (ellipsis, question also
  capped); `StoreRulesTests.swift` +5 (`canDeny` vs. a question, 4 `LinkStateErrorRules` cases).
- Current state: `bash Tools/test.sh` 189/189 (was 184 pre-this-commit — the repo's Linux-visible
  baseline in this freshly-cut worktree; Mac-only sections add more on CI). `bash
  Tools/test-server.sh` not yet re-run this commit (untouched by these files). Remaining brief
  items (1 real services, 2 prompts wiring, 4 connecting-not-signed-out guard, 5 already-answered
  2s hold, 6 one-sound-per-poll, 7's Notifier half, 9 fade-at-scroll-bottom, 10 Mac HuddleStore
  tests) are next, in `HuddleStore.swift`/`AgentHuddleApp.swift`/`Notifier.swift`/`HuddleRoot.swift`.
- Next steps: wire real services + prompts into `HuddleStore`/`AgentHuddleApp`, fix `Notifier`'s
  grant race, fix the scroll-aware fade, add Mac-only `HuddleStore` tests, then CI.
- Blockers: none.

## 2026-12-25 15:35 — PM (Johnny5), after merging the nine lanes
- What changed: run 20261225-144714-21a1 merged and pushed (`e8ca56f`). Its harness test gate stayed red only because `build` cannot run on Linux; the Mac build of the same commit is green (run 51805901085). Now pinned for the next run: `HuddleAgent.session_id`, stubs `PromptRules`/`PromptWatcher`, `SessionController.refreshedAccessToken()`, `FeedClient(refreshedTokenProvider:)`.
- Current state: the demo team works. Live mode does not yet: answers use the unwired `AnswerSocket()`, the demo switch in Settings writes a key nobody reads, prompts never reach the app, and the feed's redaction misses JSON-style secrets. The feed plugin is NOT installed on the VPS and must not be until that is fixed.
- Next steps: second harness run, lanes `server`, `prompts`, `auth`, `wire`, `look`.
- Blockers: none.

## 2026-12-25 15:05 — server lane, real feed reader
- What changed: `Server/huddle/dashboard/feed_core.py` (NEW, pure/injectable-root functions) +
  `plugin_api.py` now calls it instead of the stub. Reads, read-only: `state.db`'s
  `async_delegations`/`sessions`/`messages` (same file `founder-os` already reads), delegation
  `manifest.json` + `task-N.log` tails under `cache/delegation/live/`, and `registry.md`'s
  channel index (the arrow-line block, which — unlike my first assumption — sits under its own
  `## ` header like every project section; fixed before the first real-data run). Builds groups
  (by registry project, else the channel name from `sessions.json`, else "Other"), one PM row
  per group (from the dispatching session's own `PROGRESS:` line) and one row per delegation
  task (role from goal text, title from a `` `lane `id`` `` backtick or a path-stripped headline,
  state from manifest status + a 30-min staleness check, last-12 tool-call steps and a redacted
  terminal snapshot tailed from the log, never the whole file). `requests` is always `[]` —
  `Server/huddle/README.md` documents, with file:line citations, why no supported cross-process
  read of the gateway's open prompts exists (dashboard and gateway are separate OS processes;
  the one durable copy, `state_meta`'s prompt ledger, is explicitly documented as not a plugin
  query surface, so it is not read either). Redaction (`feed_core.redact`) runs before any
  truncation, covering tokens/AWS keys/JWT/Bearer/key=/password=/credential URLs/private-key
  blocks/env vars named *KEY*|*TOKEN*|*SECRET*|*PASSWORD*.
- Current state: `bash Tools/test-server.sh` 42/42 (was 3/3): fixture tests for every pure
  function plus one real, read-only call of `feed_core.build_feed()` against this box's actual
  `/opt/data` (found 4 real groups in ~50ms) and a 200-synthetic-delegation timing test (well
  under the 200ms budget). `test_plugin_api.py` now monkeypatches `feed_core.build_feed` for its
  two deterministic-shape tests and keeps one smoke test hitting the real route directly.
- Next steps: none planned by this lane; the PM wires the route's auth/mount after merge.
- Blockers: none.
## 2026-12-25 — lane `detail` — header/checklist/terminal to the brief
- What changed (files owned by `detail` only): `Core/Presentation/DetailText.swift` gained
  `visibleSteps(_:limit:)` — a pure, tested window function that keeps the running step (and its
  surroundings) on screen instead of silently truncating a long checklist, falling back to the
  last `limit` steps when nothing is running; `hiddenEarlierLabel(_:)` for the "N earlier" row;
  `commandLine(_:)`/`outputLines(_:limit:)` replacing the old single-string `terminalLines` so the
  Terminal panel can show up to 5 lines of real output, always the LAST lines (split on `\n`).
  `UI/Detail/Checklist.swift`: now takes `compact`, applies the window (limit 8, or 4 in compact —
  matches the MIT source's shortening) and renders the "N earlier" row above the list when steps
  are hidden. `UI/Detail/TerminalPanel.swift`: added the `Terminal` label with its icon as its own
  header row (was an overlay on top of the text, which could run text under the icon on long
  output — now icon and text never share a line) and switched to `commandLine`/`outputLines`.
  `UI/Detail/TerminalPanel.swift`'s `DetailScreen`: checklist is now unconditional (it already
  renders "No steps yet" itself) — compact mode only shortens it per the brief, it no longer
  vanishes entirely; the terminal panel still fully hides in compact, per the brief. `Agent
  HuddleTests/DetailTextTests.swift`: rewritten/extended for all of the above (window at/under/
  over limit, running step near start/middle/end, no running step, output truncation, label
  format) — net +11 tests.
- Current state: `bash Tools/test.sh` 79/79 (was 68 base-contract-pin), `bash Tools/test-server.sh`
  3/3, `swiftc -parse` clean on all three touched UI files. Nothing else in the footprint touched;
  `git status` shows only the 4 owned files. Dispatching Mac CI next.
- Next steps: CI dispatch + wait, download snapshots, compare `detail`/`permission-detail`/
  `team-request` screens to `docs/reference/sheet.jpg`, post `done` on the board.
- Blockers: none. No cross-lane contract needed — detail only consumes frozen `Core/Contract`
  types and `HuddleStore`/`Components`/`RequestCard` already pinned by other lanes' contracts.
## 2026-12-25 — lane `list` — CI round 1 review: fix the failed-row red bar
- What changed: `UI/List/GroupRow.swift` (`RowProgressBar`). CI run 51803281843 was green (80
  tests = base 70 + 10) and the `list`/`permission`/`team` snapshots otherwise matched
  `sheet.jpg` (icons always visible with no title overlap, the lime asking row + `<member
  title>` line, "failed" in red / "idle" in gray on the status line, no duplicate state word).
  But `.colorMultiply(Color.red.opacity(0.85))` on the frozen `ProgressBar`'s own low-alpha grey
  fill rendered indistinguishable from `.idle`'s plain grey bar in the snapshot — too faint a
  tint to read. Replaced with a visible `Capsule().fill(Color.red.opacity(0.45))` overlay on top
  of the grey bar instead, so `.failed` reads as muted red at a glance, not just via its status
  text.
- Current state: `bash Tools/test.sh` 78/78 unaffected (this is a View-only fix; `RowText`
  untouched). `swiftc -parse` clean on the edited file.
- Next steps: push, dispatch CI round 2, confirm the failed-row bar is now visibly red in the
  snapshot, then post `done` on the swarm board.
- Blockers: none.

## 2026-12-25 — lane `list` — group rows, team screen, done-earlier row (brief: briefs/list-full.md)
- What changed: `Core/Presentation/RowText.swift` gained the status-line precedence the brief
  calls for (asking member's own state in lime > a just-sent answer outcome in lime for 2s >
  the PM's own step, muted red when the PM itself `.failed`) as `groupStatus`/`memberStatus`,
  plus `barRepeatsStateWord`/`groupBarRepeatsStateWord`/`memberBarRepeatsStateWord` (never show
  the state word twice, left on the subtitle and right on the bar), `groupTapOpensAgentDirectly`
  (single-member group opens its agent, others open the team screen) and `anyBusy` (header dot
  lights lime on any `.working` agent — the MIT `anyBusy`, not `AttentionRules.needsAttention`
  which is shell lane's "something needs Johnny"). All ten new cases are tests in
  `RowTextTests.swift` (13 tests total in that file now). `UI/List/GroupRow.swift`: fixed the bug
  the brief names ("today an asking row keeps the PM's step") via `RowText.groupStatus`; added
  the `<member title>` line above the card when the asking agent isn't the PM; the arrow/X icons
  are always visible (not hover-only) via a new `CrossOffButton` (red "Close" pill on X hover,
  frame 12) replacing the old `opacity(hovering ? 1 : 0)` pair; lime outline keeps its soft glow
  (`.shadow`) on the asking row; tapping opens the single member directly for 1-agent groups;
  title reserves 44pt trailing so it never runs under the now-always-visible icons; the PM's
  progress bar routes through a new local `RowProgressBar` (muted red for `.failed`, no
  duplicate state word for `.failed`/`.idle`/`.done`/`.needsPermission`/`.asksQuestion` — the
  shared `ProgressRow`/`ProgressBar`/`IndeterminateBar` in the frozen `Components.swift` are
  reused, tinted/stripped of their built-in word from the outside, never edited). Tracks the
  last focused request in local `@State` so the 2s answer-outcome label survives the request's
  removal from the feed (`HuddleStore.removeRequestFromFeed`). `UI/List/TeamScreen.swift`
  (`AgentRow`): the same status/outcome/bar/icon/glow treatment, member-row scoped. `UI/List/
  ListHeader.swift`: header dot now `RowText.anyBusy(store.feed)` instead of
  `store.needsAttention`, per the brief and MIT `anyBusy`.
- Current state: `bash Tools/test.sh` 78/78 (was 68, +10 new `RowText` tests), `bash
  Tools/test-server.sh` 3/3 unaffected. `swiftc -parse` clean on every edited `UI/List/*.swift`
  file (syntax only — no SwiftUI type-checker on Linux). Not yet proven: Mac build/CI, and the
  frame-12 hover pill / always-visible-icon layout against `docs/reference/sheet.jpg` snapshots
  (UI lanes are asked to look at the `snapshots` CI artifact — pending this lane's first CI run).
- Next steps: push, dispatch CI on this branch, read the build/test result and the snapshot
  artifact next to `sheet.jpg`, fix anything found (within this lane's footprint only), then
  post `done` on the swarm board with branch/sha/test count.
- Blockers: none. Footprint respected: only `Core/Presentation/RowText.swift`, `UI/List/*.swift`,
  `Agent HuddleTests/RowTextTests.swift` touched.
## 2026-12-25 — requests lane — permission card, question card, queue bar
- What changed: `Core/Rules/RequestRules.swift` — fixed `canSend`/`buildAnswer` single-select to
  drop a pick that is no longer in the prompt's own `choices` (multi-select already filtered this
  way; single select used to trust `picks.first` blindly). Added `showsAllowButton`/
  `showsDenyButton` (board contract 14:48:16: Allow needs `kind == .permission && !hasJobs &&
  choices.contains("once")`, Deny needs `choices.contains("deny")`, independent of `hasJobs`),
  `jobsHintText` ("Pick the jobs in Slack"), `permissionKeyHints`/`questionKeyHints` (omit a key
  hint when its button/option isn't actually there), `commandIsLong` (3-line/110-char heuristic
  ported from the MIT `CommandBlock`, now testable). `UI/Requests/PermissionCard.swift`: added the
  `CommandBlock` sub-view (monospace, 3 lines collapsed, `Show all`/`Show less` scrolling inside
  180pt, `Copy` via `NSPasteboard`, description from `request.detail` above when present); Allow/
  Deny/hint/key-hints now read `RequestRules` instead of ad hoc `!hasJobs` checks; buttons disable
  while `answerOutcome == .sending`. `UI/Requests/QuestionCard.swift`: lime `HOOK`-style header
  tag from `request.detail` (uppercased); typing non-empty free text on a single-choice question
  clears its pick, picking a single-choice option clears the free text (orchestrated here over
  `HuddleStore`'s existing `picks`/`otherAnswers`/`toggleChoice`/`setOtherAnswer` API — that state
  lives in `HuddleStore`, not this lane's files, so there's no new pure Core function for it);
  `Send` stays at 0.55 opacity (not near-invisible) and disables while sending; key hints via
  `RequestRules.questionKeyHints`. `UI/Requests/RequestCard.swift`: `AnswerOutcomeLine` — `.sending`
  now shows a small `ProgressView` spinner next to "Sending…"; `.alreadyAnswered` recolored dim ->
  lime to match `.sent` (brief: both are "one lime line"). `QueueBar.swift` unchanged — already
  matched the brief (`index of count`, arrows via `store.moveInQueue`, only shown when
  `count > 1`). `Core/Rules/RequestRules.swift`'s `togglePick`/`choiceIndex`/`buildAnswer`'s
  multi-select path were already correct, untouched.
- Current state: `bash Tools/test.sh` 78/78 (was 68 + this lane's 10 new tests: stale-pick
  canSend/buildAnswer x2, whitespace-with-choices, the five new pure functions, `commandIsLong`).
  `bash Tools/test-server.sh` 3/3 (untouched by this lane, re-run to confirm nothing regressed).
  `swiftc -parse` clean on all four touched UI files. CI dispatch next.
- Next steps: dispatch Mac CI on this branch head, confirm `Executed N tests` = 78 and green,
  download snapshots and eyeball `permission`/`question`/`queue`/`long` next to
  `docs/reference/sheet.jpg`.
- Blockers: none. Footprint respected: only `Core/Rules/RequestRules.swift`,
  `UI/Requests/*.swift`, `Agent HuddleTests/RequestRulesTests.swift`, this file.
## 2026-12-25 — shell lane — HotKey, Notifier, Sound, KeyMonitor, AttentionRules
- What changed: `Core/Rules/AttentionRules.swift` (pure, tested): kept `needsAttention`/
  `shouldPlaySound`/`shouldNotify` (unused call sites still only `HuddleStore.needsAttention`,
  exact signature preserved); added `soundToPlay(newRequestCount:finishedAgentCount:soundOn:)` ->
  `AttentionSound?` (one decision per poll regardless of how many events, `.needsYou` wins over
  `.finished` when both happen in the same poll, nil when sound is off) — the mechanism for "one
  sound when several arrive in one poll"; `notificationBody(for:)` (80-char
  `maxNotificationBodyCharacters` truncation of a permission/unknown command, full text for a
  question); `idsToWithdraw(delivered:stillOpenRequestIds:)` (empty in -> empty out, the
  mechanism behind `removeAnswered`'s required no-op). `Agent HuddleTests/AttentionRulesTests.swift`:
  20 new tests covering all of the above (rising-edge sound, off-means-silent, menu-bar-hidden
  notify, one-sound-per-poll with priority, 80-char truncation incl. unknown kind, full question
  text, empty-in/empty-out withdraw). `App/Shell/HotKey.swift`: real Carbon
  `InstallEventHandler`/`RegisterEventHotKey`; new `isRegistered` (false, no crash, if another app
  owns ⌃⌥A or any Carbon call fails — `handlerRef` is torn down again so a failed registration
  leaves zero side effects). `App/Shell/KeyMonitor.swift`: `start` now idempotent (guards
  `monitor == nil`, a second call while running is a no-op — was always installing a second
  monitor before). `App/Shell/Sound.swift`: real `NSSound(named:)` playback, `playAttention()`
  ("Funk") unchanged signature, new `playFinished()` ("Glass") per the board's cross-lane
  contract; both silent via `isSilenced` (CI headless, snapshot dir, or an XCTest process — same
  three-way check `Notifier` uses). `App/Shell/Notifier.swift`: real
  `UNUserNotificationCenter` behind a new `NotificationCentering` protocol so
  `UNUserNotificationCenter.current()` (traps unbundled) is only ever reached lazily through an
  injectable `centerProvider` closure — the real app's convenience init gates it on the same
  `isHeadless` check, a test constructs `Notifier` with the designated init and its own fake and
  bypasses that gate entirely. `notify`/`notifyFinished` ask permission once (`askedPermission`
  flag, never at launch), post title + `AttentionRules.notificationBody`, never a Allow/Deny
  action (no category registered — v1 has none). Clicking any notification calls `openAgent` with
  the posted `agentId` (its only non-default action). `removeAnswered` checks `!deliveredIds.isEmpty`
  before doing anything else, so it is a true no-op (never reaches the center) when nothing was
  ever posted. `App/Shell/PanelFocus.swift` unchanged — already a real, correct implementation
  (`makeFirstResponder(nil)` keeps a text field from grabbing the cursor on open).
- Current state: `bash Tools/test.sh` 88/88 (was 68, +20 `AttentionRulesTests`), `bash
  Tools/test-server.sh` 3/3, both on this Linux box. `swiftc -parse` clean on every file in
  `App/Shell/` (syntax only — AppKit/Carbon/UserNotifications symbols don't resolve on Linux,
  real typechecking happens on Mac CI). No file outside this lane's footprint touched;
  `AgentHuddleApp.swift`/`HuddleStore.swift` (core/PM-owned, frozen) left exactly as they were —
  they still call `Sound.playAttention()` from `handleFinished` rather than the new
  `playFinished()`, and nothing yet calls `AttentionRules.soundToPlay`/`notificationBody`/
  `idsToWithdraw`; per the board's pinned contract ("core must NOT call either yet... the PM
  wires both after the merge") that wiring is the PM's job post-merge, not this lane's.
- Next steps: push, dispatch Mac CI, confirm Build+Test green with `Executed 88 tests`, report.
- Blockers: none.

## 2026-12-25 — shell lane — CI GREEN (run 51802974715, head e310584)
- CI result: all steps succeeded — Project-file-is-generated check, Build, Test (`Executed 90
  tests, with 0 failures` = base 70 (68 Linux-side `swift test` + 2 Mac-only
  `SnapshotRunnerTests`) + this lane's 20 new `AttentionRulesTests`), Server plugin tests (3
  passed), App opens, Snapshots, snapshot artifact uploaded, build log uploaded. No Linux
  regression (`bash Tools/test.sh` 88/88, `bash Tools/test-server.sh` 3/3 on this box before
  dispatch). Posted `done` to the run board.
- Current state: shell lane's gates (test/server/build) all green on this exact SHA. Nothing
  left to do for this lane.
- Next steps: none for shell; the PM wires `Sound.playFinished()`/`AttentionRules.soundToPlay`/
  `notificationBody`/`idsToWithdraw` into the frozen `AgentHuddleApp.swift` after merge (per the
  board's pinned contract), and merges this branch.
## 2026-12-25 15:02 — lane `answer` — real AnswerSocket over `/api/ws`
- What changed: settled the handshake (`docs/design/answer-path.md`, brief item 1): a native
  client authenticates with its OWN bearer token as `?token=` on the WS upgrade (no ws-ticket
  round trip — that endpoint exists for browsers, which can't set `Authorization` on an upgrade);
  `session.resume` is the attach `approval.respond`/`clarify.respond` require
  (`SUBSCRIPTION_REQUIRED`, `gateway/session_authority.py:1549-1557`); any identity with a
  `user_id` gets `session:approve`/`session:respond` by default, so a second client (Agent Huddle
  alongside Hermes Desktop) is not blocked on capability; nothing in the gateway special-cases a
  Slack-started session's attach/answer, though this is read-only reasoning, not exercised against
  a live gateway. `Core/Answer/AnswerFrames.swift`: added `sessionResume`, `isGatewayReady`,
  `matchedReply(rpcId:in:)`, `receipt(from:)` — pure handshake frame + reply parsing, by JSON-RPC
  `id`, skipping unrelated events. `App/Answer/AnswerSocket.swift`: real `AnswerSocket` behind an
  injected `AnswerTransport`/`AnswerConnection` seam (`URLSessionWebSocketTask` in production) —
  connects on demand, `session.resume`, sends ONE answer, waits 10s for its reply, closes; retries
  once for any failure before the answer frame was sent, never after (`AnswerSocketError
  .afterSend`: "The answer may not have arrived. Check Slack."); a definite refusal reply (stale
  generation, choice not offered, no permission, storage unavailable) maps to its own plain
  sentence. Kept the no-arg `init()` compiling (swarm contract: lane `core` wires
  `init(baseURL:tokenProvider:)` into `AgentHuddleApp.swift` after merge). Tests: 5 new
  `AnswerFrames` cases (both platforms) + 8 new `AnswerSocketTests` (Mac-only, scripted fake
  transport: resolved, already resolved, refused, timeout, dropped before/after sending, events
  first, two concurrent answers).
- Current state: `bash Tools/test.sh` 73/73 (was 68 — the 5 universal `AnswerFrames` cases; the 8
  `AnswerSocketTests` are Mac-only and do not run on Linux). `bash Tools/test-server.sh` 3/3
  unaffected. `harness verify answer`'s `build` gate prints NOT RUN here (expected, darwin-only) —
  dispatching Mac CI next.
- Found, outside this lane's footprint: `HuddleStore.respond`'s catch uses `String(describing:
  error)` instead of `error.localizedDescription` (`App/HuddleStore.swift:287`), so none of this
  commit's careful plain-sentence `AnswerSocketError` messages actually reach Johnny through that
  call site yet — flagged in `answer-path.md` and on the swarm board; one-line fix for whoever owns
  that file.
- Next steps: dispatch CI on this branch, confirm green + `Executed N tests` = 70 (Mac baseline per
  the board) + 13 (5 Core + 8 socket), report.
- Blockers: none.

## 2026-12-25 15:05 — lane `answer` — CI GREEN (run 51803849753, head ee740d8)
- CI result: `xcodebuild build + test (macOS)` job SUCCEEDED on the shared runner. Build, Test,
  Server plugin tests, App opens, Snapshots, Upload steps all succeeded. `Executed 83 tests, with
  0 failures` (base 70 + 13: 5 `AnswerFrames` handshake cases + 8 `AnswerSocketTests`, matching the
  board's `base70+N` convention). Server plugin tests `3 passed, 0 failed` (unaffected).
- Current state: done per the shared rules (CI green on final SHA, test count = base + added).
  Posted `done` to the swarm board.
- Next steps: none for this lane; the PM merges and wires `AnswerSocket.init(baseURL:
  tokenProvider:)` into `AgentHuddleApp.swift`, and fixes `HuddleStore.respond`'s
  `String(describing: error)` (flagged above) so this lane's plain-sentence errors actually reach
  Johnny.
- Blockers: none.
## 2026-12-25 15:15 — auth lane — comment-only: note core's resolved demoMode/connectionChanged contract
- What changed: core posted (round-2 board, 15:09) `HuddleStore.demoMode` (get/set, passthrough to
  `AppSettings.showDemoOverride`, calls `connectionChanged()` on set) and that `connectionChanged`
  is now wired in `AppDelegate` — exactly the two gaps this lane flagged as `need`/`gotcha`. Both
  only exist in core's own worktree until the harness merges (same as shell's `Sound.playFinished`/
  answer's `AnswerSocket.init`, which core itself isn't calling yet either) — referencing
  `store.demoMode` now would fail THIS branch's build against the current `HuddleStore.swift`.
  Left `UI/Settings/SettingsScreen.swift`'s `liveSettings`/`connectionChanged()` workaround in
  place (CI-proven, run 51804495630) and updated its doc comment to point the PM at the exact
  swap to make post-merge: drop `liveSettings`, bind `demoTeamBinding` straight to `store.demoMode`.
  No functional change — `git diff` is comment-only.
- Current state: `bash Tools/test.sh` 81/81 unchanged. Last CI (run 51804495630, head 5335276)
  is green: Build/Test/Server/App-opens/Snapshots all succeeded, `Executed 95 tests, with 0
  failures` (81 Linux-visible + 12 Mac-only `AuthTests` + 2 Mac-only `SnapshotRunnerTests`).
  Snapshots (`settings`/`settings-connected`) reviewed with vision against the design: clean
  layout, correct labels/colors (Sign in = lime, Sign out = neutral, demo toggle present), no
  clipping/overlap. `settings-connected`'s empty URL field is `SnapshotRunner`'s own fixture never
  setting `store.dashboardURL` for that variant (core-owned file), not a Settings screen bug.
- Pushing this comment-only commit WITHOUT a third CI round (no code changed, prior SHA already
  proved green; `AGENTS.md` asks lanes to budget ~3 CI rounds).
- Next steps: none — lane complete pending the harness merge, at which point the PM applies the
  one-line `demoMode` swap this comment documents.
- Blockers: none.

## 2026-12-25 15:12 — auth lane — CI round 1 fix: missing `timeout` default through the protocol
- What changed: CI run 51804339035 (head 61021b7) failed Build: `SessionController.swift:149:72:
  error: missing argument for parameter 'timeout' in call`. `LoopbackListener.waitForCallback`'s
  default `timeout: TimeInterval = 300` only applies when called on the concrete type — Swift
  doesn't carry default argument values through a protocol requirement's dynamic dispatch, and
  `SessionController` calls it on the protocol-typed `listener: LoopbackListening?`. Fixed: pass
  `timeout: 300` explicitly at that one call site.
- Current state: `bash Tools/test.sh` 81/81 unchanged, `swiftc -parse` clean on every `App/Auth`/
  `UI/Settings` file. Pushing this as CI round 2.
- Next steps: dispatch, wait, confirm green + matching test count, download `settings`/
  `settings-connected` snapshots, report.
- Blockers: none.

## 2026-12-25 15:05 — auth lane — PKCE, LoopbackListener, SessionController, Keychain, Settings
- What changed: `Core/Auth/PKCE.swift`: real `S256` challenge (CryptoKit on Mac, a pure-Swift
  SHA-256 fallback for Linux, both proven against the RFC 7636 Appendix B vector + two more known
  SHA-256 vectors in `AuthTests`), `makeVerifier` explicit `SystemRandomNumberGenerator`, new
  `validatedBaseURL(_:)` (https-only except loopback for tests, strips a trailing slash/path/
  query/fragment Johnny pasted) used by both `SessionController` and Settings' validation message.
  `App/Auth/LoopbackListener.swift`: real `Network.framework` implementation behind a new
  `LoopbackListening` protocol (binds 127.0.0.1 only, one callback, verifies `state`, answers
  "You can close this tab.", 5-minute timeout, `stop()`/a second `bind()` closes any previous
  listener and fails its pending wait with `.cancelled`). `App/Auth/SessionController.swift`:
  full `signIn`/`signOut`/`validAccessToken` (init/method signatures unchanged per the queen's
  round-2 "frozen" decision — new `transport`/`opener`/`makeListener` params are all defaulted),
  a `SessionTransport` protocol + `URLSessionAuthTransport` matching
  `hermes_cli/dashboard_auth/routes.py`'s `auth_native_token`/`refresh`/`logout` shapes verbatim
  (read-only grep, never called against the live dashboard outside Johnny's own real sign-in),
  parallel-caller-shared refresh via one coalesced `Task`, 401→clear+`.notSignedIn` vs
  503/network→keep-session-and-throw, Cancel via `withTaskCancellationHandler` (no new HuddleStore
  API needed for that). `App/Auth/KeychainTokenStore.swift`: real `SecItemAdd`/
  `SecItemCopyMatching`/`SecItemUpdate`/`SecItemDelete`, `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`
  (this device only), `service` injectable so tests never touch Johnny's real item.
  `UI/Settings/SettingsScreen.swift`: local URL draft (`NoteField`, saves on Return or "Sign in",
  never per keystroke), one red sentence on an invalid URL, `Sign in`/`Cancel`/`Sign out` button
  (`Sign out` never the lime primary), `Show demo team` switch. `AuthTests.swift`: 16 tests run on
  Linux (`Core/Auth` only — `App/Auth`/`UI/Settings` use AppKit/Network/Security/SwiftUI, which
  only compile for real in Xcode; guarded `#if canImport(HuddleCore)` same pattern as
  `SnapshotRunnerTests`), +12 Mac-only tests (`SessionControllerTests`/`KeychainTokenStoreTests`,
  fakes for `SessionTransport`/`LoopbackListening`, never touch the real Keychain/network).
- Current state: `bash Tools/test.sh` 81/81 (was 68 at branch cut, +13 net in `AuthTests` since
  the old 3-test stub suite is replaced), `bash Tools/test-server.sh` 3/3 (untouched),
  `swiftc -parse` clean on every `App/Auth`/`UI/Settings` file (syntax-only — Linux has no
  AppKit/Network/Security to type-check against; the Mac-only tests + CI's `xcodebuild build test`
  are what actually compile/run that code). Not pushed/dispatched to CI yet.
- Two gaps outside this lane's footprint, posted to the swarm board (`need`/`gotcha`, both for
  core, not blocking): (1) `HuddleStore` exposes no `demoMode` get/set (only `dashboardURL`), so
  the brief's "Show demo team" switch uses a second `AppSettings()` instance on the same
  `.standard` suite as a workaround (safe — `AppSettings` holds no state besides that suite, so
  the two stay in sync); a `HuddleStore.demoMode` property mirroring `dashboardURL` would let
  Settings drop that workaround. (2) `AppDelegate` never sets `store.connectionChanged` — Settings
  calls it after saving the URL or toggling demo team per the brief, but nothing rebuilds the
  feed/session services from `AppSettings` yet, so neither visibly takes effect until the app
  restarts. Did not touch `AgentHuddleApp.swift`/`HuddleStore.swift` (core-owned, frozen).
- Next steps: push, dispatch Mac CI, confirm build+test green and the Mac-only
  `SessionControllerTests`/`KeychainTokenStoreTests` pass for real, download `settings`/
  `settings-connected` snapshots and check against `docs/reference/sheet.jpg`, report SHA/run id/
  test count.
- Blockers: none (the two gaps above are workarounds + flagged, not blockers).
## 2026-12-25 — feed lane — client, transport, staleness, grouping rules
- What changed: `Core/Feed/FeedClient.swift` rewritten — `HTTPTransport.get` now returns a
  `TransportResponse` (statusCode/data/contentType) instead of bare `Data`, so `FeedClient` can
  map status codes without ever trying to JSON-decode an HTTP error body. `FeedClient.fetch()`:
  401 asks the token provider once more and retries exactly once, then throws `.signedOut`; 404 ->
  `.notInstalled` ("The team feed is not installed on the server", verbatim); 5xx -> `.serverError`;
  a transport throw (network error) -> `.networkError`; an HTML body (by `Content-Type` or by
  sniffing the first bytes when mislabeled — `FeedResponseRules.looksLikeHTML`, a redirect to a
  login page lands here too) -> `.signedOut`, checked BEFORE decoding so it's never mistaken for a
  decode failure; any decode failure, or a successfully-decoded `version > 1`, -> `.needsUpdate`
  ("This app needs an update to read the team feed", verbatim) — both read the same to the user:
  the app doesn't understand what the server sent. All five are `FeedClientError: LocalizedError`
  with plain-sentence `errorDescription`s, no raw case names. `RedirectPolicy.mayFollow(from:to:)`
  (pure, Core/Feed): the Bearer token may only follow a same-host redirect; added because the
  Bearer token must never leak to a different host on a redirect.
  `App/Feed/URLSessionTransport.swift` (Mac-only, not part of the Linux `HuddleCore` package —
  checked with `swiftc -parse`, clean): ephemeral `URLSessionConfiguration` (no cookies, no
  cache), 15s timeout, 5 MB body cap (`URLSessionTransportError.bodyTooLarge`), and a
  `URLSessionTaskDelegate` redirect callback that calls `RedirectPolicy.mayFollow` — cross-host
  redirects are never followed (`completionHandler(nil)`); same-host redirects are followed with
  the same token explicitly re-attached (not relying on OS-version-dependent default header
  forwarding).
  `Core/Rules/GroupingRules.swift` rewritten per the contract board + brief: `isDismissed` now
  keys the "crossed-off row returns" check on `workingSince > crossedOffAt` (or an open request),
  NOT `updatedAt` — `updatedAt` moves on every step of ongoing work, so the old rule brought a
  working agent straight back on the very next poll after Johnny crossed it off; `workingSince`
  only moves when a genuinely new stretch of work starts. `workingSince == nil` stays hidden
  (brief: "it stays hidden"). `visibleGroups`'s group-level cross-off applies the same rule to
  "any member". `orderedGroups` now buckets by state across the WHOLE group (0 asking — oldest
  open request's `createdAt` first, 1 working, 2 failed, 3 idle, 4 done/other) instead of only
  "has an open request or not"; ties keep the feed's own order (an enumerated+offset stable sort)
  so nothing reshuffles between polls when nothing material changed. `doneEarlierGroups` now
  accepts `.idle` alongside `.done` (not just `.done`), uses the LATEST `updatedAt` across the
  whole group as "last change" (one stale agent doesn't collapse a group another member just
  touched), and a `.failed` member always disqualifies a group, however old. `recentGroups` and
  `doneEarlierGroups` both guard `!agents.isEmpty` explicitly so a group with an empty `agents`
  array can never surface as a blank row or feed an `allSatisfy` vacuous-true bug. All five public
  `GroupingRules` signatures and `FeedStaleness.linkState`'s signature are unchanged (board
  decision, queen 14:48:21).
  `Agent HuddleTests/FeedTests.swift`: rewrote the dismissal tests that pinned the old
  `updatedAt`-based behaviour (now pinned to `workingSince` instead, plus a test proving
  `updatedAt` alone no longer brings a row back); added coverage for the group-level "any member"
  rule, the new 5-bucket order (including the asking-bucket oldest-first tie-break and a
  same-bucket-stays-stable-across-polls check), done-earlier's idle/failed/last-change rules, the
  empty-`agents` defensive case, `RedirectPolicy`, `FeedResponseRules`, and every `FeedClient`
  branch (success, 401-retry-then-success, 401-twice-signed-out, 404, 5xx, network error, HTML
  body, version>1, undecodable body, token-provider-throws). 68 (round-2 baseline) -> 98 (30 new).
- Current state: `bash Tools/test.sh` 98/98 (was 68), `bash Tools/test-server.sh` 3/3 unaffected,
  `swiftc -parse` on `App/Feed/URLSessionTransport.swift` clean. No new `.swift` files added
  (helpers/types live inside the four owned files per the shared rules); only the claimed
  footprint touched. Not yet pushed/CI'd — next step.
- Next steps: push, dispatch Mac CI, confirm `Executed N tests` = 70 (shared baseline mentioned in
  the brief) + this lane's additions, confirm build gate green, report SHA/run id/count.
- Blockers: none. Nothing posted on the board (14:47:52-14:56:10) touches this lane's footprint;
  `detail` and `shell` are already CI-green and didn't change anything I own.

## 2026-12-25 15:10 — lane core — all 17 PM-found defects fixed
- What changed (`App/HuddleStore.swift`, `App/AgentHuddleApp.swift`, `App/AppSettings.swift`,
  `UI/HuddleRoot.swift`, `Core/Demo/DemoTeam.swift`, `Core/Store/*`): (1) `handleKey` scopes to
  what's on screen — `.team(groupId)` searches only that team's own agents
  (`ActiveRequestRules.firstRequesting`), never the first request of any group. (2) `allow`/`deny`
  do nothing unless `AllowDenyRules.canAllow`/`canDeny` says so (binding board contract), and
  every key/button is ignored while that request's outcome is `.sending`. (3) the key monitor
  ignores keys when the first responder is an `NSTextView` or ⌘/⌃/⌥ is held (MIT
  `handleKeyDown`); Escape keeps a non-empty text field, else closes the panel. (4) answered
  request ids are remembered (`AnsweredRequestFilter`) and filtered out of every poll until the
  feed itself stops listing them, so an answered card can't reappear and re-fire `onNewRequest`.
  (5) polling skips a tick while one is in flight instead of cancelling it, and surfaces
  `.stale(since:)` (`FeedStaleness`) after 30s with no success even while a fetch is still
  outstanding. (6) errors show `error.localizedDescription`; a `SignedOutError` protocol
  (`Core/Store/PollingRules.swift`) maps either lane's "not signed in" case to
  `LinkState.signedOut` — `SessionControllerError` conforms via an extension in
  `AgentHuddleApp.swift`. (7) the link line's one button calls `refreshNow()` for Retry,
  `signInAction` for Sign in (opens Settings instead with no URL saved). (8)
  `HuddleStore.configure(feedSource:responder:)` + `connectionChanged` rebuild services and swap
  them into the SAME store (no restart); `dashboardURL`'s setter and a new `demoMode` get/set
  (passthrough to `AppSettings.showDemoOverride`, auth lane's need) both trigger it.
  `AppSettings.demoMode` is now legacy/inert so `SessionController.signOut()`'s write can never
  silently flip a saved-URL app back into the demo team. (9) `AppDelegate` conforms
  `NSPopoverDelegate`; `popoverDidClose` calls `setPanelOpen(false)` (an outside-click close
  previously never did). (10) the attention/finished sounds only play when `store.soundOn`; the
  finished notification only posts when the menu bar is hidden. (11) ⌃⌥A (`hotKeyPressed`,
  distinct from a manual click's `togglePopover`) focuses an open-but-unfocused panel instead of
  closing it; only closes when open AND focused. (12) `FeedDiff` no longer traps on a duplicate
  agent id (`Dictionary(_:uniquingKeysWith:)`). (13) `dismiss(_:)` timestamps cross-offs with
  `feed.generatedAt` (the feed's own clock), not the Mac's wall clock. (14) `DemoTeam`: the video
  render request now attaches to `Polish · Watch Videos` (was `Idea Scout`); every PM has its own
  steps/terminal matching its own row instead of one shared "render the hook" template; members
  have real names (`Dev · Render`/`Captions`/`Scoring`/`Drafting`, not `Dev 1`); `workingSince` is
  set for every `.working` agent. (15) `assignColors` lists every PM id (list order) before any
  member id, so the four video rows land on blue/pink/orange/purple as in the reference video.
  (16) `Tools/run-app.sh <variant>` launches with `HUDDLE_DEMO=<variant>` via `open --env`;
  `RUN_LOCAL.md` documents each one. (17) a short bottom fade (`OverflowRules.showsFade`) hints
  there's more to scroll once content is taller than the panel.
- Current state: `bash Tools/test.sh` 84/84 (was 68; +16 new tests across `StoreRulesTests`/
  `DemoTeamTests`, one per fixable pure-function defect), `bash Tools/test-server.sh` 3/3
  unaffected. `swiftc -parse` clean on every touched App/UI file (syntax only — no Mac compiler
  here). Board: posted `contract`s for the new `HuddleStore.demoMode` seam and
  `connectionChanged` wiring (auth lane's two open asks), and a `gotcha` confirming the answer
  lane's `error.localizedDescription` fix landed in this same commit.
- Next steps: push, dispatch Mac CI on this branch, confirm green + `Executed 84 tests`, report
  SHA/run id.
- Blockers: none.

## 2026-12-25 14:50 — PM (Johnny5), review of round 2
- What changed: contract pins before the lanes start. `HuddleAgent.working_since` (crossed-off rows need it), `RequestResponder` returns an `AnswerReceipt`, `HuddleStore.staleAge` (age of the feed, not of the row) and `connectionChanged`. The `AnswerSocket` stub now throws instead of reporting an unsent answer as allowed.
- Current state: PM re-ran the test and server gates; ready to merge to `main` once CI is green on this commit.
- Next steps: merge, then nine lanes through the harness. Lane `core` owns the shared store and app-delegate fixes found in this review.
- Blockers: none.

## 2026-12-25 — scaffold round 2 fix — SnapshotRunnerTests `@MainActor` isolation
- What changed: CI run 51800696520 (head e83d487) failed Build: 3 errors, `call to main
  actor-isolated static method 'isBlank' in a synchronous nonisolated context`
  (`SnapshotRunnerTests.swift:15,16,20`). `SnapshotRunner` is `@MainActor` but its XCTest callers
  are plain (non-actor) test methods. Fix: marked `isBlank`/`colorsApproximatelyEqual`
  `nonisolated` — they're pure pixel math on an already-in-hand `NSBitmapImageRep`/`NSColor`, no
  `HuddleStore`/AppKit-main-thread state, so isolation was never needed.
- Current state: Linux gate unaffected (68/68, this file's body never compiles on Linux). This
  is round-2 CI round 2 (round-1's own first CI round, `scaffold-round2.md`'s PM review, needed
  one fix too — same actor-isolation class of bug, now a documented gotcha in MEMORY.md).
- Next steps: push, dispatch, wait, confirm green + matching test count, download snapshots,
  write the A-G report.
- Blockers: none.

## 2026-12-25 — scaffold round 2 — items A, B, C, E, F, G (App/UI layer + docs + claims)
- What changed: `App/AppSettings.swift` (NEW, item A): `UserDefaults`-backed, injectable suite;
  `demoMode` defaults TRUE until a dashboard URL is saved, so `Tools/run-app.sh`'s normal launch
  now shows the demo team (previously an empty signed-out panel — the bug this review opened
  with). `App/HuddleStore.swift` rewritten (item B): a real feed loop (`start`/`stop`/
  `setPanelOpen`/`refreshNow`, `PollingRules` 3s/10s), `FeedDiff`-based new-request/finished
  events, visible `AnswerOutcome` (`sending`/`sent(label)`/`alreadyAnswered`/`failed`) replacing
  the old `try?`-swallowed `respond`, `dismiss(group:)`/`dismiss(agent:)` as one `[String:
  Double]` (id -> time crossed off, `GroupingRules` rewritten to match), `back()` using
  `NavigationRules` (single-member group -> list, else -> team), `QueueRules`-backed
  `focusedRequest`/`moveInQueue`, `otherAnswers` free text, list/team-level `handleKey`,
  `ColorAssignment`-backed `robotColor(for:)` stable across list/team/detail, and an injected
  `jumpOpener` (`store.jump(to:)` never opens anything in tests/CI). `App/AgentHuddleApp.swift`
  rewritten (item C): `showAttention` never calls `PanelFocus.focus` and never changes the route
  if already showing an open request; opens the LIST (not detail); real ⌃⌥A constants
  (`kVK_ANSI_A`, `controlKey | optionKey`); the MIT `robotGlyph` template image (lime tint on
  attention) replaces the emoji; constructs `KeychainTokenStore`/`FeedClient`/`AnswerSocket` from
  `AppSettings` once demo mode is off and a URL is saved, via the new `App/Auth/SessionController.swift`
  seam (`signIn`/`signOut`/`validAccessToken() async throws`, owned by the auth lane).
  `App/Feed/URLSessionTransport.swift` (NEW, feed lane claim extended in claims.json): a real
  `HTTPTransport` over `URLSession`. `UI/Components.swift` (item E): restored the MIT
  `phaseAnimator` bounce/sweep, frozen via a new `huddleFreezeAnimations` environment key only
  `SnapshotRunner` sets; `ProgressRow` numbers lime / word faint, never repeats the state word
  once real progress exists; added `NoteField`/`KeyHints` (ported from the MIT
  `RequestPanels.swift`). `UI/HuddleRoot.swift` (item G): one link line under the header for
  `signedOut`/`stale`/`failed` with one button, from the new `Core/Store/LinkLineText.swift`.
  `UI/List`, `UI/Detail`, `UI/Requests`, `UI/Settings` updated for the new contract (`choices`/
  `question`/`multiSelect`/`hasJobs`, no more `HuddleQuestion`), `store.robotColor(for:)`, the
  lime outline now on team/detail too, hidden crossed-off members, `AnswerOutcomeLine`, a
  `.unknown`-kind card with only "In Slack". `App/SnapshotRunner.swift` rewritten (item F): four
  new screens (`permission-detail`, `team-request`, `settings-connected`, `link-failed`), sizes
  each PNG to its actual content (`NSHostingController.fittingSize`, two-pass layout) instead of
  a fixed 340x560, and a real pixel-sampling blank check (`isBlank`, proven in
  `SnapshotRunnerTests.swift`, guarded `#if canImport(HuddleCore)` so it only compiles/runs on
  Mac). `docs/design/feed-contract.md`/`answer-path.md` updated to match item D's contract
  rewrite (committed in the prior round-2 commit); `docs/design/link-probe.md` gained the
  sign-in facts section. `claims.json` updated: feed lane's claim extended to `App/Feed/`.
- Current state: `bash Tools/test.sh` 68/68, `bash Tools/test-server.sh` 3/3,
  `gen_xcodeproj.py` 60 app + 11 test files (was 49+9), `pbxcheck.py` clean, `harness doctor
  --save` unchanged (still 68). Nothing built on a Mac since this batch — next step is push +
  dispatch CI on the new head.
- Next steps: push, dispatch CI, read jobs/logs/test-count, fix any round found, download the
  13 snapshots to `agent-huddle-work/snapshots/scaffold2/` and look at them next to
  `docs/reference/sheet.jpg`, then write the A-G report.
- Blockers: none.

## 2026-12-25 — scaffold dev round 2 — item D (contract) + B's pure Store helpers + E's StatusText
- What changed (PM review `scaffold-round2.md` @ 9e5c423): read `/opt/hermes/tui_gateway/contracts/canonical.py`
  (`ClarifyRespondParams`), `canonical_sessions.py` (`CanonicalApprovalParams`,
  `CanonicalPendingPrompt`), `gateway/session_pending_controls.py`, `approval/clarify_gateway.py`
  (read-only, never touched the running gateway). Rewrote the contract to match:
  `HuddleRequest` gains `choices: [String]`, `question: String?`, `multiSelect: Bool`,
  `hasJobs: Bool`; dropped the invented `questions: [HuddleQuestion]` (the real wire is one
  request = one question, or none). Deleted `QuestionOption`/`HuddleQuestion` (no longer map to
  anything real). `RequestKind` gains `.unknown` (unrecognised kind strings now decode there,
  never `.question` — a `.question` fallback would let the user "answer" something invented).
  `RequestAnswer` collapsed to `.choice(String)` / `.multiChoice([String])` (Allow/Deny are both
  just picking one of the prompt's own `choices`; no more separate deny-note state).
  `AnswerFrames` rewritten to the real `approval.respond`/`clarify.respond` shapes (`session_id`,
  `execution_generation`, `prompt_id`, `choice`/`answer`, a JSON-RPC `id`); missing
  `session_id`/`execution_generation` now `throw` (`AnswerFrameError`) instead of silently
  sending `""`/`0`. Multi-select answer is the gateway's own JSON-array-string encoding
  (`AnswerFrames.encodeMultiSelect`, matches `approval/clarify_gateway.py:217-234`). New
  `Core/Contract/StoredSession.swift` (access/refresh token, expiry, provider, user_id, login_id)
  replaces the three-value tuple `TokenStore` used. `PKCE.authorizeURL` gains `state`;
  `PKCE.challenge(for:)` now `throws` (`PKCEError.challengeNotImplemented`) instead of returning
  the verifier unchanged (that looked finished and was cryptographically wrong).
  `FeedClient.tokenProvider` is now `async throws -> String`. `RequestRules` (requests lane) and
  `GroupingRules` (feed lane) rewritten onto the new shapes; `GroupingRules`'s dismissal is now
  one `[String: Double]` (id -> time crossed off) covering both groups and agents, with the
  return-when-working-or-has-a-request rule (item B.4, tested). New PM-owned `Core/Store/`:
  `PollingRules`, `FeedDiff`, `QueueRules`, `ColorAssignment` (ported from the MIT
  `HuddleStore.assignColors`), `NavigationRules`, `AnswerOutcome`/`AnswerResultText`,
  `LinkLineText` — the pure helpers `App/HuddleStore.swift` needs for items B/G (not written yet
  this commit). New `Core/Presentation/StatusText.swift` (item E): the one lower-case,
  video-verbatim source (`needs permission`, `asks a question`) `RowText` and `DetailText` both
  now delegate to. `DemoTeam` rewritten: attention variants (`permission`/`question`/`queue`/
  `long`) now return the full 8-group list with the request attached to the matching row (item
  F.1), and every member gets its own distinct steps/terminal/progress instead of a copy of its
  PM's.
- Current state: `bash Tools/test.sh` 68/68 (was 17), `harness doctor --save` updated
  `baseline.tests` 17 -> 68, `build` still the one committed `known_failure` (darwin-only). Every
  new/changed Core file has real tests (`ContractTests`, `DemoTeamTests`, `AnswerTests`,
  `AuthTests`, `RequestRulesTests`, `FeedTests`, `RowTextTests`, `DetailTextTests`, new
  `StoreRulesTests`). Nothing in App/UI updated yet — this commit is Core-only, so the app does
  not compile against it yet on a Mac (next commits: `App/HuddleStore.swift` rewrite, then
  App/UI call sites).
- Next steps: B (HuddleStore rewiring), A (AppSettings + demo-by-default), C (AppDelegate), E
  (Components look fixes), G (link line in HuddleRoot), F (snapshot variants + sizing + blank
  check), then docs/claims/CI.
- Blockers: none.

## 2026-12-25 16:25 — scaffold dev — CI GREEN (run 51796147442, head 41cd78e)
- CI result: `build-test` job SUCCEEDED on `MacBook-Pro-agenthuddle`. Build: `** TEST BUILD
  SUCCEEDED **`. Test: `Executed 17 tests, with 0 failures` (matches `baseline.tests: 17` — the
  three distinct `Executed N tests` lines, 7/10/17, are per-suite/per-bundle totals from the same
  17 methods). Server plugin tests: `3 passed, 0 failed`. App opens: still running after 8 s,
  headless (no window/status item), then killed by its own PID only. Snapshots: all 9 PNGs
  written (`list`, `team`, `detail`, `permission`, `question`, `queue`, `long`, `empty`,
  `settings`), none missing/blank. Downloaded to
  `/opt/data/projects/agent-huddle-work/snapshots/scaffold/` and reviewed with vision: every
  screen renders fully (no clipping/overlap/missing elements); real defects found: (1)
  `ProgressRow`'s label said "Idle" for `.needsPermission`/`.asksQuestion`/`.failed` agents
  (contradicted the status line above it) — fixed below; (2) all demo agents share the same
  canned steps/terminal (`DemoTeam.demoSteps`/`demoTerminal` helpers), so a step/terminal mismatch
  across different demo variants is expected scaffold behaviour, not a bug — a lane building the
  real feed won't inherit this since real data isn't templated; (3) PNGs have white bands above
  and below the panel (render frame is a fixed 340x560, taller than the actual popover content —
  cosmetic, not a functional defect).
- What changed after the green run: `UI/Components.swift`'s `ProgressRow` now shows "Needs
  permission"/"Asks a question"/"Failed" instead of a misleading "Idle" for those states (defect
  1 above). This is a one-line-risk, PM-owned shared-file fix; pushing it as CI round 4 to get a
  final head SHA that is both green AND free of this known defect.
- Current state: everything in `Done means` is satisfied except re-confirming green on this
  exact fix's SHA (in progress).
- Next steps: wait on the round-4 run, confirm `Executed 17 tests` + green, note the final SHA,
  write the final report.
- Blockers: none.

## 2026-12-25 16:15 — scaffold dev
- What changed: fix CI round 2's only failure. `.github/workflows/ci.yml`: Build and Test steps
  now pass `-derivedDataPath .build/xcode` (same path `Tools/run-app.sh`/"App opens"/"Snapshots"
  already expect) — without it xcodebuild used the default `~/Library/Developer/Xcode/DerivedData/...`
  location, so "App opens" couldn't find the built binary ("binary not found at
  .build/xcode/Build/Products/Debug/Agent Huddle.app/...").
- Current state: CI run 51795950038 (head `dd5928e`) — Build SUCCEEDED, Test green (`Executed 17
  tests, with 0 failures` — matches `baseline.tests`), Server plugin tests green (3 passed), then
  "App opens" FAILED on the missing-binary path above; "Snapshots" never ran (job stopped). This
  is CI round 3 after the derived-data-path fix; Linux gate unaffected (no Swift source changed).
- Next steps: push, dispatch, wait, confirm App opens + Snapshots actually run and stay green,
  download the snapshots artifact and look at every PNG.
- Blockers: none.

## 2026-12-25 16:05 — scaffold dev
- What changed: fix CI round 1's only build error. `App/SnapshotRunner.swift`: marked the whole
  `enum SnapshotRunner` `@MainActor` and switched its delay from `DispatchQueue.main.asyncAfter`
  to `Task { @MainActor in try? await Task.sleep(...) }` — a `DispatchQueue`/bare `Task` closure
  is NOT automatically main-actor-isolated even when it runs on the main queue, so the previous
  code's calls into `HuddleStore()` / `store.feed` / `store.route` (all main-actor-isolated) were
  18 compile errors ("main actor-isolated property 'X' can not be mutated from a nonisolated
  context"), all confined to this one file (checked the full run's uploaded logs — no other
  errors anywhere).
- Current state: CI run 51795749658 (head `bcb940c`) — `build-test` job FAILED at the `Build`
  step on exactly those 18 errors; every other step never ran. Fixed locally, Linux gate still
  17/17, `gen_xcodeproj.py` unchanged (same file set). This is CI round 2.
- Next steps: push, dispatch, wait on the new head SHA's run, read jobs + `Executed N tests`,
  look at the snapshots artifact once green.
- Blockers: none.

## 2026-12-25 15:40 — scaffold dev
- What changed: `.harness.json` (`test`=`bash Tools/test.sh`, `server`=`bash Tools/test-server.sh`,
  `build`=xcodebuild, `platform.build: darwin`, `known_failures: ["build"]`, branch base/integration
  `main`, `append_only` handoff.md+MEMORY.md, `baseline.tests: 17`) — `harness doctor --save` run,
  red gate matches committed known_failures, nothing changed (already correct). `.github/workflows/ci.yml`
  (push to main+scaffold, workflow_dispatch, cancel-in-progress: true, runs on
  `[self-hosted, macOS, johnny-mac]`): generated-project check, Build, Test, Server plugin tests,
  then "App opens" (`HUDDLE_CI_HEADLESS=1 HUDDLE_DEMO=1`, launches the binary directly — not
  `open`/`run-app.sh` — so the PID is known and ONLY that PID is killed afterward, never a
  name-based `pkill` that could hit a copy Johnny is running himself), then "Snapshots"
  (`HUDDLE_CI_HEADLESS=1 HUDDLE_SNAPSHOT_DIR=...`, uploaded as artifact `snapshots`). Every step
  posts a commit comment and survives the runner sleeping mid-job (build-log always uploaded).
  `AgentHuddleApp.swift`: `HUDDLE_CI_HEADLESS` now short-circuits `applicationDidFinishLaunching`
  before any status item/popover is created — CI's two runtime checks are provably invisible on
  Johnny's own screen. `docs/design/feed-contract.md` (full JSON example matching the Swift test
  fixture verbatim) and `docs/design/answer-path.md` (the /api/ws frames, who builds what, what's
  unproven). RUN_LOCAL.md / MEMORY.md updated with verified commands and the real repo layout.
  `/opt/data/projects/agent-huddle-work/briefs/claims.json` written (8 disjoint lane slices).
- Current state: `bash Tools/test.sh` 17/17, `bash Tools/test-server.sh` 3/3, `pbxcheck.py` clean,
  `harness doctor --save` clean (test/server PASS, build FAIL matches known_failures) — all on
  this Linux box. Nothing built on a Mac yet; this is the last scaffold commit before the first
  CI dispatch.
- Next steps: push, dispatch `ci.yml` on `scaffold`, wait on the run by head SHA, read the result,
  fix and re-push if red, download+look at the `snapshots` artifact once green.
- Blockers: none; first real risk is whatever the Mac compiler finds that `-parse` on Linux
  cannot (AppKit/SwiftUI/Carbon API usage was written from idioms proven in
  `PlaylistDJTools`/the MIT `oss-ref`, but none of it has compiled on a real Xcode yet).

## 2026-12-25 15:20 — scaffold dev
- What changed: `Tools/test.sh` (green on Linux: `SUMMARY: 17 passed, 0 failed`), `Tools/run-app.sh`,
  `Tools/ci_comment.py`, `.vscode/{launch,tasks,settings}.json`, `THIRD_PARTY_NOTICES.md` (full
  MIT text + copyright line from `oss-ref/LICENSE`, upstream repo + commit `00d7efb`).
  `Server/huddle/dashboard/{manifest.json,plugin_api.py}` (stub `GET /feed` returns an empty,
  contract-valid `HuddleFeed` JSON — snake_case, `version` 1, real `generated_at`).
  `Server/huddle/tests/test_plugin_api.py` (mounts the router in a bare FastAPI app, per the
  xcode-project-from-linux skill's rule that a 401 from the real gateway proves nothing about a
  route). `Tools/test-server.sh` (auto-creates `Tools/.server-venv` with fastapi/httpx/pytest if
  the system python lacks them, prints `SUMMARY: N passed, M failed`) — green: 3/3.
- Current state: `bash Tools/test.sh` 17/17 green, `bash Tools/test-server.sh` 3/3 green, both on
  this Linux box. Xcode project generated and `pbxcheck.py`-clean (previous entry); nothing built
  on a Mac yet.
- Next steps: `.harness.json`, `.github/workflows/ci.yml`, `docs/design/feed-contract.md` +
  `docs/design/answer-path.md`, `claims.json`, RUN_LOCAL.md/MEMORY.md updates, `harness doctor
  --save`, then push and dispatch the first Mac CI run.
- Blockers: none.

## 2026-12-25 15:05 — scaffold dev
- What changed: `Tools/gen_xcodeproj.py` (copied + constants changed: app `Agent Huddle`, tests
  `Agent HuddleTests`, module `Agent_Huddle`, bundle id `com.collabcoders.AgentHuddle`, team
  `599267FNH5`, macOS 14.0, Swift 5 mode, version 0.1.0, `INFOPLIST_KEY_LSUIElement = YES`,
  sandbox off). Ran it: generated `Agent Huddle.xcodeproj/project.pbxproj` (49 app sources, 9
  test sources, 0 resource folders) + shared scheme `Agent Huddle.xcscheme` (build+test both
  targets). `pbxcheck.py` against the generated project and PlaylistDJTools' as a reference:
  0 dangling refs, 0 missing file refs, build-setting diff is empty except our intentional
  `INFOPLIST_KEY_LSUIElement`.
- Current state: project file generated and self-checked; still unbuilt by real Xcode (no Mac
  run yet). Linux Core gate unchanged, 17/17.
- Next steps: `Tools/test.sh`/`run-app.sh`/`ci_comment.py`, `.vscode/*`, `THIRD_PARTY_NOTICES.md`,
  `Server/huddle` plugin stub + `Tools/test-server.sh`, `.github/workflows/ci.yml`, docs
  (`feed-contract.md`, `answer-path.md`), `claims.json`, `.harness.json`, `harness doctor --save`,
  then push and dispatch the first Mac CI run.
- Blockers: none.

## 2026-12-25 14:45 — scaffold dev
- What changed: App + UI layer. `App/HuddleStore.swift` (@MainActor ObservableObject: feed,
  linkState, `HuddleRoute` navigation list→team→agent→settings, dismissedIds, picks/denyNotes,
  sound/compact; all decisions delegate to `GroupingRules`/`AttentionRules`/`RequestRules`).
  `App/AgentHuddleApp.swift` (`@main` entry + `AppDelegate`: status item, transient popover
  holding `HuddleRoot`, no Dock icon, demo team on launch). `App/SnapshotRunner.swift`
  (`HUDDLE_SNAPSHOT_DIR`: renders list/team/detail/permission/question/queue/long/empty/settings
  offscreen to 2x PNGs, exits non-zero on any missing/blank one). Shell/Auth/Answer app stubs
  (`App/Shell/{HotKey,KeyMonitor,PanelFocus,Notifier,Sound}.swift`,
  `App/Auth/{LoopbackListener,BrowserOpener,KeychainTokenStore}.swift`, `App/Answer/AnswerSocket.swift`)
  — real call sites, no-op bodies where the real OS wiring is each lane's job.
  `UI/HuddleRoot.swift` + `UI/Components.swift` ported from the MIT source onto our contract
  types (shared, PM-owned). Per-lane screen stubs: `UI/List/*` (ListHeader, GroupListScreen,
  GroupRow, TeamScreen, DoneEarlierRow), `UI/Detail/*` (DetailHeader, Checklist, TerminalPanel,
  DetailScreen), `UI/Requests/*` (RequestCard, PermissionCard, QuestionCard, QueueBar),
  `UI/Settings/SettingsScreen.swift`.
- Current state: not yet buildable by Xcode (no generated project yet — next step). Brace/paren
  balance checked in Python for every new file; Core gate (`swift test`) still 17/17 on Linux
  (App/UI files aren't part of the Linux package, by design — AppKit/SwiftUI only compile on
  the Mac). Nothing here has been built or run on a Mac yet.
- Next steps: `Tools/gen_xcodeproj.py` + generated `.xcodeproj` + shared scheme, `pbxcheck.py`
  clean, `Tools/test.sh`/`run-app.sh`/`ci_comment.py`, `.vscode/*`, `THIRD_PARTY_NOTICES.md`,
  `Server/huddle` plugin stub + `Tools/test-server.sh`, `.github/workflows/ci.yml`, docs
  (`feed-contract.md`, `answer-path.md`), `claims.json`, `.harness.json`, `harness doctor --save`.
- Blockers: none; the first real risk check is the Mac CI build, which needs the generated
  project first.

## 2026-12-25 14:22 — scaffold dev
- What changed: lane-owned Core rule/presentation stub files with final signatures and plain
  bodies: `Core/Presentation/RowText.swift` (list), `Core/Presentation/DetailText.swift` (detail),
  `Core/Rules/RequestRules.swift` (requests), `Core/Rules/AttentionRules.swift` (shell),
  `Core/Rules/GroupingRules.swift` (feed), `Core/Auth/PKCE.swift` + `NativeToken` (auth),
  `Core/Feed/FeedClient.swift` + `HTTPTransport`/`FeedStaleness` (feed), `Core/Answer/AnswerFrames.swift`
  (answer). One EMPTY `XCTestCase` per lane (`RowTextTests`, `DetailTextTests`, `RequestRulesTests`,
  `AttentionRulesTests`, `AuthTests`, `FeedTests`, `AnswerTests`) — placeholders for each lane to
  fill in, contribute 0 tests today.
- Current state: `swift test --package-path Tools/CorePackage` still green, 17/17 (unchanged —
  the new test classes are intentionally empty). No file here belongs to two lanes.
- Next steps: App/UI layer (AgentHuddleApp, HuddleStore, Shell/Auth/Answer app stubs, UI
  List/Detail/Requests/Settings stubs, HuddleRoot/Components ported from the MIT source),
  generated pbxproj, Server/huddle plugin stub, CI, docs, claims.json.
- Blockers: none.

## 2026-12-25 14:12 — scaffold dev
- What changed: `Core/Demo/DemoTeam.swift` — deterministic `HuddleFeed` builder from an injected
  `now`, matching the MIT reference's `Demo.swift` variants via `HUDDLE_DEMO`
  (unset/`1`/`permission`/`question`/`queue`/`long`/`empty`). Default variant: the four video-spec
  rows verbatim, plus one failed group, one idle group, two groups done >1h ago (8 groups total,
  PM first in every group). `DemoTeamTests.swift`: 10 tests, one per variant plus determinism.
- Current state: `swift test --package-path Tools/CorePackage` green, 17/17.
- Next steps: Presentation/Rules/Auth/Feed/Answer lane stub files + empty XCTestCase per lane,
  then the App/UI layer, generated pbxproj, CI, docs, claims.json.
- Blockers: none.

## 2026-12-25 14:05 — scaffold dev
- What changed: Core contract types (`Agent Huddle/Core/Contract/*.swift`): AgentRole, AgentState,
  StepKind/StepState, HuddleStep, HuddleProgress, TerminalSnapshot, QuestionOption/HuddleQuestion,
  HuddleRequest (+RequestKind), HuddleAgent, HuddleGroup/HuddleFeed, RequestAnswer, LinkState,
  FeedSource/RequestResponder/TokenStore protocols. All Codable/Equatable/Sendable with explicit
  public init, snake_case CodingKeys, unknown-enum-string fallback. `Tools/CorePackage` wired up
  (symlinks to `Agent Huddle/Core` and `Agent HuddleTests`), module `HuddleCore`.
  `Agent HuddleTests/ContractTests.swift`: 7 tests incl. a decode of the full feed-contract example
  (embedded as a fixture string, to be mirrored in `docs/design/feed-contract.md`).
- Current state: `bash`-equivalent `swift test --package-path Tools/CorePackage` green, 7/7, on
  the Linux toolchain. No app/UI code, no generated Xcode project, no CI yet.
- Next steps: Demo/DemoTeam.swift, then the Presentation/Rules/Auth/Feed/Answer lane stub files
  + their empty test classes, then the App/UI layer, generated pbxproj, CI, docs, claims.json.
- Blockers: none.

## 2026-12-25 13:29 — PM (Johnny5)
- What changed: Johnny installed the Mac runner (`MacBook-Pro-agenthuddle`, GitHub API: online, label johnny-mac). RUN_LOCAL.md + MEMORY.md updated. The no-argument install worked with the Keychain token, so the previous entry's token-page route is not needed.
- Current state: no app code, no CI run yet.
- Next steps: scaffold by one standard dev, then the harness run.
- Blockers: none.

## 2026-12-25 13:28 — PM (Johnny5)
- What changed: RUN_LOCAL.md step 2 now installs the runner with a one-hour registration token from the repo's settings page; the Keychain token path was refused (401) on 2026-12-03.
- Current state: runner not installed yet (0 runners on the repo).
- Next steps: Johnny runs RUN_LOCAL.md steps 1-2; then PM confirms it is online and continues with the scaffold.
- Blockers: Mac builds wait for the runner.

## 2026-12-25 13:50 — PM (Johnny5)
- What changed: docs only. MEMORY.md and the link probe now name the dashboard plugins already enabled on the VPS that overlap the feed (`founder-os`, `org-console`, `harness`); the feed lane must reuse or extend one before adding `huddle`.
- Current state: unchanged, nothing to run yet.
- Next steps: as in the entry below.
- Blockers: none.

## 2026-12-25 13:40 — PM (Johnny5), #brainstorming thread 1798203876.507289
- What changed: Project created. Docs only, no app code yet: design with decisions D1–D12 (`docs/design/2026-12-25-agent-huddle.md`), link probe findings (`docs/design/link-probe.md`), the reference video read frame by frame (`docs/reference/`), MEMORY.md with every decision from the thread, RUN_LOCAL.md, AGENTS.md, `Tools/install-ci-runner.sh`. Moved to home channel C0D017UCTS9 (#agent-huddle) on Johnny's word; building continues there through the harness.
- Current state: nothing to run yet. Link probe: the route is the Hermes dashboard URL with Johnny's sign-in (native PKCE is advertised) plus a read-only plugin; three items unproven (real sign-in from his Mac, answering a Slack-started session's prompt from a second client, plugin mount without a restart).
- Next steps (in the home channel):
  1. Johnny runs the Mac runner install for this repo (RUN_LOCAL.md). Until it is online no Mac build can run.
  2. Scaffold by one `standard` dev: repo shape per MEMORY.md conventions, Core contract types + stubs + demo team, generated project, `Tools/test.sh`, `Tools/run-app.sh`, `ci.yml`, `.vscode/launch.json`, `.harness.json` (`harness doctor --save`), `THIRD_PARTY_NOTICES.md`. One stub file + one empty test class per lane.
  3. Harness run, lanes in parallel: list + team screen, detail screen, request cards, menu-bar shell (panel, hotkey, sound, notification), sign-in + settings, feed client + grouping rules, VPS feed plugin, and a spike lane for the answer path.
  4. Milestones for Johnny: M1 app opens on his Mac with the demo team and looks like the video; M2 live team list after sign-in; M3 answering from the app.
- Blockers: none for the scaffold on Linux; Mac builds wait for the runner.
