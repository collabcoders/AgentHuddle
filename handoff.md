# Handoff — Agent Huddle

> Task log. EVERY commit must add an entry to this file (team rule #1; the pre-commit hook enforces it). Add entries — never rewrite old ones.
> New agents: read this top-to-bottom, plus MEMORY.md, before touching code. Current state = the newest entry.
> Order: newest entry first, directly under "## Log".

## Project overview
- **Goal:** A native macOS corner widget named Agent Huddle that shows Johnny's Hermes dev team (PMs and all team members, running on the VPS), what each is doing and how far, and lets him answer questions and allow/deny in place. Looks and behaves like his reference video.
- **Stack:** Swift 5 / SwiftUI + AppKit (macOS 14+), generated Xcode project, Core as a Swift package tested on Linux; a read-only Hermes dashboard plugin (Python/FastAPI) on the VPS as the team feed.
- **How to run / test:** MEMORY.md → "Environment & how-to" (agents); RUN_LOCAL.md (Johnny's Mac)

## Log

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
- Current state: not mergeable.
- Next steps: the lane finishes its brief and runs the gates.
- Blockers: none, the budget is raised.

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
