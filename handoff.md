# Handoff — Agent Huddle

> Task log. EVERY commit must add an entry to this file (team rule #1; the pre-commit hook enforces it). Add entries — never rewrite old ones.
> New agents: read this top-to-bottom, plus MEMORY.md, before touching code. Current state = the newest entry.
> Order: newest entry first, directly under "## Log".

## Project overview
- **Goal:** A native macOS corner widget named Agent Huddle that shows Johnny's Hermes dev team (PMs and all team members, running on the VPS), what each is doing and how far, and lets him answer questions and allow/deny in place. Looks and behaves like his reference video.
- **Stack:** Swift 5 / SwiftUI + AppKit (macOS 14+), generated Xcode project, Core as a Swift package tested on Linux; a read-only Hermes dashboard plugin (Python/FastAPI) on the VPS as the team feed.
- **How to run / test:** MEMORY.md → "Environment & how-to" (agents); RUN_LOCAL.md (Johnny's Mac)

## Log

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
